# Architecture decision records

These decisions are accepted and implemented. The README keeps a one-line summary of each one. This file is the full record.

### ADR-001: People use Identity Center

Human access is IAM Identity Center permission sets. The foundation does not create IAM users, IAM user passwords, or IAM user access keys. Root credentials stay offline and are used only for the tasks that require root. See [docs/root-account-lockdown.md](root-account-lockdown.md).

### ADR-002: Automation uses GitHub OIDC

Deploy roles trust GitHub's OIDC issuer. The `sub` claim is limited to this repository and to the branch or GitHub Environment that is allowed to deploy. Workflows receive no static AWS credentials. Production applies run from the GitHub environment `prod` and require a reviewer.

### ADR-003: Three top-level OUs

The organization has a Security OU, a Workloads-Dev OU, and a Workloads-Prod OU. The management account holds the organization, the SCPs, and IAM Identity Center. Application workloads go in the workload OUs. Security tooling is delegated to the Security account so a compromise of a workload account does not own the trail or the detectors.

Milestone 4 creates that organization, the three OUs, and one member account in each OU: Security, Dev, and Prod. The management account already exists and stays in the organization root. Organizations cannot move it into an OU, and service control policies do not apply to it.

### ADR-004: SCPs are guardrails

SCPs deny classes of action that the foundation must prevent (for example disabling the trail, leaving the organization, or weakening the account baseline). Access is granted only by identity-based policies and permission sets, which stay least privilege. Exceptions are explicit, reviewed, and covered by tests. Milestone 5 is the deny set, attached to OUs and covered by `terraform test`.

### ADR-005: Remote state is encrypted, versioned, and locked with an S3 lockfile

State is not committed. The backend bucket is encrypted with a customer-managed KMS key (rotation on), versioned, and blocks public access. Uploads that are not TLS, or that do not name that key, are denied. `.terraform.lock.hcl` is committed so provider versions and hashes are reproducible. Variable files (`*.tfvars`) stay local; only `*.tfvars.example` templates are committed.

Locking uses Terraform's native S3 lockfile (`use_lockfile = true`), which needs Terraform 1.10 or later. Terraform writes a `.tflock` object beside the state object and relies on S3 conditional writes. DynamoDB locking is deprecated in Terraform and this foundation does not create a lock table: one less datastore, and the lock is covered by the same bucket policy as the state. Noncurrent versions, including lock-object versions, expire after 90 days, with the five newest retained.

The bootstrap root module is applied once with local state, then its own state can be migrated into the bucket. See [bootstrap/state-backend](../bootstrap/state-backend). Server access logs for the state bucket go to a second bucket encrypted with SSE-S3, because S3 log delivery does not support an SSE-KMS destination. Organization CloudTrail data events for both buckets are recorded by the trail in [`envs/security`](../envs/security).

### ADR-006: Detective controls live in the Security account

Organization CloudTrail, GuardDuty, and IAM Access Analyzer use a delegated administrator in the Security account. A billing alarm watches estimated charges so a mistake during bootstrap is visible before the organization trail exists. The alarm is created by hand during root lockdown and codified in milestone 10. ADR-013 records how that split is applied.

### ADR-007: Member accounts are created here and closed by hand

The organization is a root module, [`organization`](../organization), applied from the management account. State for it lives at `organization/terraform.tfstate` in the bootstrap bucket. This foundation has one organization, so the configuration is not a reusable module.

Each member account is created with `iam_user_access_to_billing = DENY` and `role_name = OrganizationAccountAccessRole`. Billing stays in the management account. The role is the administrator Organizations pre-creates in the member so the management account can reach it until Identity Center permission sets exist. It is not a day-to-day login. Service control policies will still apply to that role. The role name and the billing setting are create-only, and the Organizations API does not return them, so Terraform will not plan a replacement when a later refresh cannot read them back.

`close_on_deletion = false` and `lifecycle { prevent_destroy = true }` are set on the organization, every OU, and every member account. Removing an account from this configuration does not close it. Closing an account is a separate manual step in the management account, after that account is empty of workloads.

Account creation is serialized, and each account may take many minutes. The resource timeout is 60 minutes. Email addresses are required sensitive variables with no defaults.

The organization uses feature set `ALL` and enables service control policies and tag policies. Trusted access is turned on for CloudTrail, GuardDuty, IAM Identity Center, IAM Access Analyzer, and AWS Config. That switch does not create a trail, a detector, an analyzer, a recorder, or an Identity Center instance. Milestone 10 adds the trail, the detector, and the analyzer without creating the organization again. AWS Config remains later. Tag policies are enabled so one can be attached later; until a policy is attached, nothing is enforced.

### ADR-008: Guardrails are a separate root, attached to OUs, and tested offline

Service control policies live in [`scps`](../scps), not in the organization root. Account and OU creation is protected with `prevent_destroy`. Policy text will change more often than the account layout, and a bad policy plan must not share state with those accounts. OU ids are variables, copied from the organization outputs. `terraform_remote_state` would require the state bucket and credentials before a plan, which would make the offline tests depend on AWS.

Attachments target organizational units only. The first apply targets Workloads-Dev. Security and Workloads-Prod are added after a deny has been confirmed there. The variable check rejects the organization root and account ids. SCPs do not apply to the management account; attaching these policies to the root would still hit every member account at once, so this module does not do that. `FullAWSAccess` stays on the root. These policies only add denies.

Each document is refused above 5120 characters, which is the quota these policies were written for. AWS raised the published quota to 10240 characters in May 2026. The smaller ceiling stays so a guardrail remains reviewable. The exempt principal list applies only to the region restriction and to changes that disable CloudTrail, GuardDuty, AWS Config, or IAM Access Analyzer. Leaving the organization, creating IAM users or access keys, calling AWS as root, and writing a public S3 ACL have no exemption. The exemption is an IAM role ARN. This module does not create that role.

`DeletePublicAccessBlock` uses the same IAM action as enabling Block Public Access, and an SCP cannot see the booleans. The S3 statement denies public canned ACLs and public grant headers instead of that action. Policy text is `jsonencode`, not an `aws_iam_policy_document` data source, because the offline test mocks the AWS provider and that mock would hide the document.

### ADR-009: Four permission sets, short Admin sessions, group assignments

People receive access from IAM Identity Center permission sets, not from IAM users. The instance already exists. [`identity-center`](../identity-center) reads it and does not create a second one. It does not create users. Membership stays in the directory. Terraform assigns groups.

There are four sets. Admin is `AdministratorAccess` for one hour, for the management account and for break-glass. ReadOnly is `ReadOnlyAccess` for four hours. SecurityAudit is the `SecurityAudit` managed policy plus `ReadOnlyAccess`, also four hours, for the Security account. DevPowerUser is `PowerUserAccess` for four hours, and only in workload accounts. A plan that assigns DevPowerUser in the management account fails. Four hours is a working session. One hour is the longest standing AdministratorAccess session this foundation will grant. None of them is a twelve-hour session.

ReadOnlyAccess can read data. ViewOnlyAccess is the tighter console-only alternative and is documented on the root, not attached.

DevPowerUser carries a customer-managed permissions boundary, `DevPowerUserBoundary`, referenced by name. The policy has to exist in the target account before the assignment. The JSON document allows the ceiling a boundary needs, then denies IAM users and keys, organization changes, the same security-service disable actions as the SCPs, and changes to the boundary or to a role that does not wear it. The document uses an account wildcard, not an account ID. The optional module under `identity-center/modules/dev-power-user-boundary` creates that policy in one account.

MFA is required on every sign-in, with authenticator apps or security keys. That control lives in the Identity Center console. This module does not pretend to set it.

### ADR-010: GitHub OIDC trust is an exact subject, split into plan and deploy

Automation in the dev account assumes a role with GitHub Actions OIDC. [`github-oidc`](../github-oidc) is its own root, applied in the dev account after the organization, the dev SCP, and Identity Center. The provider is not created in the management account. Prod uses its own root, recorded in ADR-012. This root stays in the dev account.

The issuer is `token.actions.githubusercontent.com`. The audience is `sts.amazonaws.com`. AWS does not validate thumbprints for this issuer. The thumbprint list stays an optional variable.

Two roles share a one-hour session and a permissions boundary named `GhaDevBoundary`. `gha-dev-plan` trusts only `repo:ORG/REPO:pull_request`. It has `ReadOnlyAccess`, state read, and lock-object writes under a key prefix. `gha-dev-deploy` trusts `repo:ORG/REPO:ref:refs/heads/main` and `repo:ORG/REPO:environment:dev`. It does not trust pull requests. Its identity policy is a variable allowlist, not `AdministratorAccess`. `iam:PassRole` is granted only for explicit role ARNs, never with a wildcard.

The trust condition is `StringEquals` on the whole `sub` claim. `StringLike`, and `*` in the organization, repository, ref, or environment, are rejected. A wildcard on the organization or repository would let another repository mint a token for this role.

The boundary allows a ceiling and then denies IAM users and keys, organization changes, disabling CloudTrail, GuardDuty, AWS Config, or IAM Access Analyzer, and edits to the boundary. This root creates that policy because it runs in the dev account. `pull_request_target` is not in the trust. Fork pull requests must not be given this token.

### ADR-011: Pull-request CI is static and does not use pull_request_target

[`.github/workflows/pr-ci.yml`](../.github/workflows/pr-ci.yml) runs on pull requests to `main` and on pushes to `main`. It does not use `pull_request_target`.

The workflow has no AWS credentials, no OIDC permission, and no repository secrets. It checks formatting, `terraform validate`, TFLint, and `terraform test` with `-backend=false`. It runs Gitleaks over the full git history, Checkov 3.4.0, and Trivy. Checkov writes SARIF. Only that job has `security-events: write`. Every other job stays at `contents: read`.

`pull_request` runs the workflow from the merge commit of the pull request. The token is read-only, and secrets are not passed in. `pull_request_target` would run in the base repository, with a token that can write, and would execute the base workflow against a checkout of the fork if a step asked for that checkout. Fork code would then see credentials this repository does not grant to CI. This workflow installs tools and runs the repository, so that event is the wrong one.

A fork pull request still runs these jobs. GitHub may wait for a maintainer to approve Actions the first time that fork contributes. The SARIF upload is skipped for a fork, because GitHub does not grant `security-events: write` to that token. Checkov still fails the job when it finds a problem.

Third-party actions are pinned to full commit SHAs. Terraform is 1.17.2. TFLint is 0.66.0 and the AWS ruleset is 0.50.0 from [`.tflint.hcl`](../.tflint.hcl). Gitleaks is 8.30.1. Checkov is 3.4.0, with the same test-directory skips as pre-commit. The dev and prod deploy workflows are not this file. [`docs/github-oidc-workflow.md`](github-oidc-workflow.md) is still a sketch.

The job names to require in branch protection are listed in [CONTRIBUTING.md](../CONTRIBUTING.md). The owner turns those on by hand. This workflow does not change repository settings.

### ADR-012: Prod deploy trusts only the prod environment

Milestone 9 implements this decision. [`github-oidc-prod`](../github-oidc-prod) is a separate root, applied in the prod account with an SSO or assumed-role admin session. Its state key is `github-oidc-prod/terraform.tfstate`. It is not applied with the root user, and it is not applied in the management account.

There is no plan role. `gha-prod-deploy` trusts only `repo:ORG/REPO:environment:prod`, with `StringEquals` on that full subject and on audience `sts.amazonaws.com`. Validation rejects a wildcard, a `pull_request` subject, and a `ref:` subject. The session is one hour. The identity policy is a short read-only allowlist plus state access under `envs/prod/`. `deploy_resource_arns` has no default, and an empty list fails the plan. `iam:PassRole` exists only when `pass_role_arns` lists role ARNs.

The role wears `GhaProdBoundary`. That document keeps the `GhaDevBoundary` denies and adds denies for scheduling KMS key deletion, disabling a KMS key, deleting or stopping a CloudTrail trail, and deleting state object versions.

The shared role logic lives in [`modules/github-oidc-roles`](../modules/github-oidc-roles). The dev root calls it and keeps `moved` blocks so an existing dev state adopts the new addresses. `deploy_resource_arns` in the dev root no longer defaults to `["*"]`. A tfvars file that omitted it must set the variable before the next dev plan. `["*"]` keeps the previous grant.

The approval gate is a GitHub environment named `prod`: required reviewer `@Rekkie19`, prevent self-review, and deployment branches limited to `main`. Prevent self-review with `@Rekkie19` as the only required reviewer blocks that person from approving their own deployment. If you are the only maintainer, add a second reviewer or leave prevent self-review unchecked until a second maintainer joins. The role ARN is an environment variable, not a secret. `aws:SourceIp` is not a condition on this role. GitHub-hosted runners do not have a stable address. There is still no deploy workflow. [docs/github-oidc-workflow.md](github-oidc-workflow.md) sketches a prod job that needs the dev apply job and sets `environment: prod`.

### ADR-013: Detective controls are two roots, one per account

Milestone 10 implements this decision. The trail, GuardDuty, and IAM Access Analyzer run in the Security account. The billing metric and the delegated-administrator APIs run in the management account. [`envs/security`](../envs/security) and [`detection`](../detection) are separate roots with separate state keys. A plan for the trail does not share state with the organization or with the alarm.

Trusted access stays where [`organization`](../organization) put it. This milestone does not create a second organization. [`detection`](../detection) only registers the Security account as delegated administrator for CloudTrail, GuardDuty, and Access Analyzer.

The organization trail is multi-region, includes global service events, validates log files, and writes to a bucket encrypted with a customer-managed key. Public access is blocked. The bucket policy denies non-TLS uploads. S3 data events are limited to the Terraform state bucket and its access-log bucket. Data events are not turned on for the trail bucket itself.

GuardDuty enrolls new member accounts automatically. S3 protection is on, and the more expensive plans are off. The external-access analyzer is organization-wide. The unused-access analyzer is off until someone accepts its per-role charge.

The billing alarm watches estimated charges in us-east-1 and publishes to an encrypted SNS topic. The email address is a variable. `aws:SourceArn` limits CloudWatch to that alarm and limits CloudTrail log delivery to that trail. `aws:SourceOrgID` is not required on the CloudTrail statements, because the documented condition for that delivery is `aws:SourceArn`.

There is still no deploy workflow. These roots are applied with an SSO admin session in the account that owns them. Not with the root user.
