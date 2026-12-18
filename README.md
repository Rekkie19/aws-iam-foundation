# aws-iam-foundation

Secure AWS identity foundation, built with Terraform and operated from this repository.

The design uses AWS Organizations, IAM Identity Center for people, and GitHub Actions OpenID Connect (OIDC) for automation. There are no IAM users and no long-lived access keys. Preventive guardrails are service control policies (SCPs). Detective controls (an organization CloudTrail, GuardDuty, and IAM Access Analyzer) are delegated to a Security account. Terraform state lives in an encrypted, versioned S3 backend with locking.

Milestone 2 is the state-backend bootstrap in [`bootstrap/state-backend`](bootstrap/state-backend). Milestone 4 is the organization root in [`organization`](organization). Milestone 5 is the service control policies in [`scps`](scps). Milestone 6 is IAM Identity Center in [`identity-center`](identity-center). Milestone 7 is the GitHub Actions OIDC provider and the dev plan and deploy roles in [`github-oidc`](github-oidc). Milestone 8 is the static pull-request workflow in [`.github/workflows/pr-ci.yml`](.github/workflows/pr-ci.yml). Milestone 9 is the prod deploy role in [`github-oidc-prod`](github-oidc-prod) and the GitHub environment named `prod`. Milestone 10 is organization CloudTrail, GuardDuty, and IAM Access Analyzer in [`envs/security`](envs/security), plus delegated administrator registration and the billing alarm in [`detection`](detection). The Terraform roots deploy only when you apply them. The workflow does not. The [roadmap](#roadmap) is the order of work. Complete the [root-account lockdown](docs/root-account-lockdown.md) before those applies.

## Target architecture

This diagram is the design the later milestones implement.

```mermaid
flowchart TB
  engineer[Engineer]
  actions[GitHub Actions]

  engineer -->|"Identity Center session"| idc[Permission sets]
  actions -->|"OIDC for this repo and ref"| oidc[GitHub OIDC provider]

  subgraph awsOrg [AWS Organization]
    mgmt[Management account]

    subgraph securityOu [Security]
      security[Security account]
    end

    subgraph devOu [Workloads-Dev]
      devAccounts[Dev workload accounts]
    end

    subgraph prodOu [Workloads-Prod]
      prodAccounts[Prod workload accounts]
    end
  end

  idc --> mgmt
  idc --> security
  idc --> devAccounts
  idc --> prodAccounts

  oidc --> devRole[Dev deploy role]
  oidc --> prodRole[Prod deploy role]
  devRole --> devAccounts
  prodRole --> prodAccounts

  mgmt -->|"SCP guardrails"| securityOu
  mgmt -->|"SCP guardrails"| devOu
  mgmt -->|"SCP guardrails"| prodOu

  security -->|"delegated administrator"| detection["Org CloudTrail, GuardDuty, Access Analyzer"]

  devRole --> state["S3 state bucket, SSE-KMS, lockfile"]
  prodRole --> state
  state --> kms["Customer-managed key, rotation on"]
```

People sign in through IAM Identity Center and receive temporary credentials. GitHub Actions assumes a deploy role through OIDC. The trust policy will allow this repository only, and only the ref that should deploy. The production role is approval-gated by a GitHub environment named `prod`. SCPs apply to every OU, including Security. The Security account is the delegated administrator for the organization trail, GuardDuty, and Access Analyzer. Workloads do not run in the management account.

The state bucket is versioned, encrypted with a customer-managed key, and locked with Terraform's S3 lockfile (`use_lockfile`). Server access logs go to a second bucket. The bootstrap apply is a local admin session, described under [Deployment](#deployment). The deploy roles are separate roots.

## Architecture decisions

These decisions are accepted for the design. Milestone 2 implements ADR-005. Milestone 4 implements ADR-003 and ADR-007. Milestone 5 implements ADR-004 and ADR-008. Milestone 6 implements ADR-009. Milestone 7 implements ADR-010. Milestone 8 implements ADR-011. Milestone 9 implements ADR-012. Milestone 10 implements ADR-013. The others are still ahead.

### ADR-001: People use Identity Center

Human access is IAM Identity Center permission sets. The foundation does not create IAM users, IAM user passwords, or IAM user access keys. Root credentials stay offline and are used only for the tasks that require root. See [docs/root-account-lockdown.md](docs/root-account-lockdown.md).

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

The bootstrap root module is applied once with local state, then its own state can be migrated into the bucket. See [bootstrap/state-backend](bootstrap/state-backend). Server access logs for the state bucket go to a second bucket encrypted with SSE-S3, because S3 log delivery does not support an SSE-KMS destination. Organization CloudTrail data events for both buckets are recorded by the trail in [`envs/security`](envs/security).

### ADR-006: Detective controls live in the Security account

Organization CloudTrail, GuardDuty, and IAM Access Analyzer use a delegated administrator in the Security account. A billing alarm watches estimated charges so a mistake during bootstrap is visible before the organization trail exists. The alarm is created by hand during root lockdown and codified in milestone 10. ADR-013 records how that split is applied.

### ADR-007: Member accounts are created here and closed by hand

The organization is a root module, [`organization`](organization), applied from the management account. State for it lives at `organization/terraform.tfstate` in the bootstrap bucket. This foundation has one organization, so the configuration is not a reusable module.

Each member account is created with `iam_user_access_to_billing = DENY` and `role_name = OrganizationAccountAccessRole`. Billing stays in the management account. The role is the administrator Organizations pre-creates in the member so the management account can reach it until Identity Center permission sets exist. It is not a day-to-day login. Service control policies will still apply to that role. The role name and the billing setting are create-only, and the Organizations API does not return them, so Terraform will not plan a replacement when a later refresh cannot read them back.

`close_on_deletion = false` and `lifecycle { prevent_destroy = true }` are set on the organization, every OU, and every member account. Removing an account from this configuration does not close it. Closing an account is a separate manual step in the management account, after that account is empty of workloads.

Account creation is serialized, and each account may take many minutes. The resource timeout is 60 minutes. Email addresses are required sensitive variables with no defaults.

The organization uses feature set `ALL` and enables service control policies and tag policies. Trusted access is turned on for CloudTrail, GuardDuty, IAM Identity Center, IAM Access Analyzer, and AWS Config. That switch does not create a trail, a detector, an analyzer, a recorder, or an Identity Center instance. Milestone 10 adds the trail, the detector, and the analyzer without creating the organization again. AWS Config remains later. Tag policies are enabled so one can be attached later; until a policy is attached, nothing is enforced.

### ADR-008: Guardrails are a separate root, attached to OUs, and tested offline

Service control policies live in [`scps`](scps), not in the organization root. Account and OU creation is protected with `prevent_destroy`. Policy text will change more often than the account layout, and a bad policy plan must not share state with those accounts. OU ids are variables, copied from the organization outputs. `terraform_remote_state` would require the state bucket and credentials before a plan, which would make the offline tests depend on AWS.

Attachments target organizational units only. The first apply targets Workloads-Dev. Security and Workloads-Prod are added after a deny has been confirmed there. The variable check rejects the organization root and account ids. SCPs do not apply to the management account; attaching these policies to the root would still hit every member account at once, so this module does not do that. `FullAWSAccess` stays on the root. These policies only add denies.

Each document is refused above 5120 characters, which is the quota these policies were written for. AWS raised the published quota to 10240 characters in May 2026. The smaller ceiling stays so a guardrail remains reviewable. The exempt principal list applies only to the region restriction and to changes that disable CloudTrail, GuardDuty, AWS Config, or IAM Access Analyzer. Leaving the organization, creating IAM users or access keys, calling AWS as root, and writing a public S3 ACL have no exemption. The exemption is an IAM role ARN. This module does not create that role.

`DeletePublicAccessBlock` uses the same IAM action as enabling Block Public Access, and an SCP cannot see the booleans. The S3 statement denies public canned ACLs and public grant headers instead of that action. Policy text is `jsonencode`, not an `aws_iam_policy_document` data source, because the offline test mocks the AWS provider and that mock would hide the document.

### ADR-009: Four permission sets, short Admin sessions, group assignments

People receive access from IAM Identity Center permission sets, not from IAM users. The instance already exists. [`identity-center`](identity-center) reads it and does not create a second one. It does not create users. Membership stays in the directory. Terraform assigns groups.

There are four sets. Admin is `AdministratorAccess` for one hour, for the management account and for break-glass. ReadOnly is `ReadOnlyAccess` for four hours. SecurityAudit is the `SecurityAudit` managed policy plus `ReadOnlyAccess`, also four hours, for the Security account. DevPowerUser is `PowerUserAccess` for four hours, and only in workload accounts. A plan that assigns DevPowerUser in the management account fails. Four hours is a working session. One hour is the longest standing AdministratorAccess session this foundation will grant. None of them is a twelve-hour session.

ReadOnlyAccess can read data. ViewOnlyAccess is the tighter console-only alternative and is documented on the root, not attached.

DevPowerUser carries a customer-managed permissions boundary, `DevPowerUserBoundary`, referenced by name. The policy has to exist in the target account before the assignment. The JSON document allows the ceiling a boundary needs, then denies IAM users and keys, organization changes, the same security-service disable actions as the SCPs, and changes to the boundary or to a role that does not wear it. The document uses an account wildcard, not an account ID. The optional module under `identity-center/modules/dev-power-user-boundary` creates that policy in one account.

MFA is required on every sign-in, with authenticator apps or security keys. That control lives in the Identity Center console. This module does not pretend to set it.

### ADR-010: GitHub OIDC trust is an exact subject, split into plan and deploy

Automation in the dev account assumes a role with GitHub Actions OIDC. [`github-oidc`](github-oidc) is its own root, applied in the dev account after the organization, the dev SCP, and Identity Center. The provider is not created in the management account. Prod uses its own root, recorded in ADR-012. This root stays in the dev account.

The issuer is `token.actions.githubusercontent.com`. The audience is `sts.amazonaws.com`. AWS does not validate thumbprints for this issuer. The thumbprint list stays an optional variable.

Two roles share a one-hour session and a permissions boundary named `GhaDevBoundary`. `gha-dev-plan` trusts only `repo:ORG/REPO:pull_request`. It has `ReadOnlyAccess`, state read, and lock-object writes under a key prefix. `gha-dev-deploy` trusts `repo:ORG/REPO:ref:refs/heads/main` and `repo:ORG/REPO:environment:dev`. It does not trust pull requests. Its identity policy is a variable allowlist, not `AdministratorAccess`. `iam:PassRole` is granted only for explicit role ARNs, never with a wildcard.

The trust condition is `StringEquals` on the whole `sub` claim. `StringLike`, and `*` in the organization, repository, ref, or environment, are rejected. A wildcard on the organization or repository would let another repository mint a token for this role.

The boundary allows a ceiling and then denies IAM users and keys, organization changes, disabling CloudTrail, GuardDuty, AWS Config, or IAM Access Analyzer, and edits to the boundary. This root creates that policy because it runs in the dev account. `pull_request_target` is not in the trust. Fork pull requests must not be given this token.

### ADR-011: Pull-request CI is static and does not use pull_request_target

[`.github/workflows/pr-ci.yml`](.github/workflows/pr-ci.yml) runs on pull requests to `main` and on pushes to `main`. It does not use `pull_request_target`.

The workflow has no AWS credentials, no OIDC permission, and no repository secrets. It checks formatting, `terraform validate`, TFLint, and `terraform test` with `-backend=false`. It runs Gitleaks over the full git history, Checkov 3.4.0, and Trivy. Checkov writes SARIF. Only that job has `security-events: write`. Every other job stays at `contents: read`.

`pull_request` runs the workflow from the merge commit of the pull request. The token is read-only, and secrets are not passed in. `pull_request_target` would run in the base repository, with a token that can write, and would execute the base workflow against a checkout of the fork if a step asked for that checkout. Fork code would then see credentials this repository does not grant to CI. This workflow installs tools and runs the repository, so that event is the wrong one.

A fork pull request still runs these jobs. GitHub may wait for a maintainer to approve Actions the first time that fork contributes. The SARIF upload is skipped for a fork, because GitHub does not grant `security-events: write` to that token. Checkov still fails the job when it finds a problem.

Third-party actions are pinned to full commit SHAs. Terraform is 1.17.2. TFLint is 0.66.0 and the AWS ruleset is 0.50.0 from [`.tflint.hcl`](.tflint.hcl). Gitleaks is 8.30.1. Checkov is 3.4.0, with the same test-directory skips as pre-commit. The dev and prod deploy workflows are not this file. [`docs/github-oidc-workflow.md`](docs/github-oidc-workflow.md) is still a sketch.

The job names to require in branch protection are listed in [CONTRIBUTING.md](CONTRIBUTING.md). The owner turns those on by hand. This workflow does not change repository settings.

### ADR-012: Prod deploy trusts only the prod environment

Milestone 9 implements this decision. [`github-oidc-prod`](github-oidc-prod) is a separate root, applied in the prod account with an SSO or assumed-role admin session. Its state key is `github-oidc-prod/terraform.tfstate`. It is not applied with the root user, and it is not applied in the management account.

There is no plan role. `gha-prod-deploy` trusts only `repo:ORG/REPO:environment:prod`, with `StringEquals` on that full subject and on audience `sts.amazonaws.com`. Validation rejects a wildcard, a `pull_request` subject, and a `ref:` subject. The session is one hour. The identity policy is a short read-only allowlist plus state access under `envs/prod/`. `deploy_resource_arns` has no default, and an empty list fails the plan. `iam:PassRole` exists only when `pass_role_arns` lists role ARNs.

The role wears `GhaProdBoundary`. That document keeps the `GhaDevBoundary` denies and adds denies for scheduling KMS key deletion, disabling a KMS key, deleting or stopping a CloudTrail trail, and deleting state object versions.

The shared role logic lives in [`modules/github-oidc-roles`](modules/github-oidc-roles). The dev root calls it and keeps `moved` blocks so an existing dev state adopts the new addresses. `deploy_resource_arns` in the dev root no longer defaults to `["*"]`. A tfvars file that omitted it must set the variable before the next dev plan. `["*"]` keeps the previous grant.

The approval gate is a GitHub environment named `prod`: required reviewer `@Rekkie19`, prevent self-review, and deployment branches limited to `main`. The role ARN is an environment variable, not a secret. `aws:SourceIp` is not a condition on this role. GitHub-hosted runners do not have a stable address. There is still no deploy workflow. [docs/github-oidc-workflow.md](docs/github-oidc-workflow.md) sketches a prod job that needs the dev apply job and sets `environment: prod`.

### ADR-013: Detective controls are two roots, one per account

Milestone 10 implements this decision. The trail, GuardDuty, and IAM Access Analyzer run in the Security account. The billing metric and the delegated-administrator APIs run in the management account. [`envs/security`](envs/security) and [`detection`](detection) are separate roots with separate state keys. A plan for the trail does not share state with the organization or with the alarm.

Trusted access stays where [`organization`](organization) put it. This milestone does not create a second organization. [`detection`](detection) only registers the Security account as delegated administrator for CloudTrail, GuardDuty, and Access Analyzer.

The organization trail is multi-region, includes global service events, validates log files, and writes to a bucket encrypted with a customer-managed key. Public access is blocked. The bucket policy denies non-TLS uploads. S3 data events are limited to the Terraform state bucket and its access-log bucket. Data events are not turned on for the trail bucket itself.

GuardDuty enrolls new member accounts automatically. S3 protection is on, and the more expensive plans are off. The external-access analyzer is organization-wide. The unused-access analyzer is off until someone accepts its per-role charge.

The billing alarm watches estimated charges in us-east-1 and publishes to an encrypted SNS topic. The email address is a variable. `aws:SourceArn` limits CloudWatch to that alarm and limits CloudTrail log delivery to that trail. `aws:SourceOrgID` is not required on the CloudTrail statements, because the documented condition for that delivery is `aws:SourceArn`.

There is still no deploy workflow. These roots are applied with an SSO admin session in the account that owns them. Not with the root user.

## Security model

Milestone 11 completes this STRIDE-lite assessment: abuse cases, existing controls, and residual risk. The notes below are the frame. They do not mean the controls exist yet, and they do not record accepted risk.

### Assets

- Organization, OU layout, and SCPs
- IAM Identity Center permission sets and assignments
- GitHub OIDC provider, trust policy, and deploy roles
- Terraform state bucket, lock, and plan output
- CloudTrail, GuardDuty, and Access Analyzer configuration
- Root credentials and recovery channels, which stay outside this repository

### Trust boundaries

- Engineer browser or CLI to IAM Identity Center
- GitHub Actions runner to the AWS deploy role, crossed only with an OIDC token
- Management account to member accounts, constrained by SCPs
- Security account to organization-wide logs and findings
- Operator workstation to the state backend

### Actors to consider

- The repository owner, operating with a permission set
- GitHub Actions for this repository and the allowed ref
- A pull request or dependency that changes a workflow, a policy, or a provider
- A stolen session or a stolen OIDC token
- Anyone who obtains root credentials or a recovery channel

### STRIDE-lite

| Category | What milestone 11 will examine | Status |
| --- | --- | --- |
| Spoofing | OIDC `sub` too wide; Identity Center federation; confused deputy on the deploy role | Open |
| Tampering | State object, SCP documents, workflow files, lock file | Open |
| Repudiation | Root sign-in, deploy-role sessions, production approvals, CloudTrail integrity | Open |
| Information disclosure | State bucket, CI logs, plan output, tfvars, Access Analyzer findings | Open |
| Denial of service | SCP that blocks remediation, disabled trail or GuardDuty, state lock stuck, surprise spend | Open |
| Elevation of privilege | Wildcard permission sets, root access keys, ability to edit trust policies or workflows without review | Open |

### Out of scope for this model

Workload application security, guest operating-system hardening, and vulnerabilities in AWS services themselves. Report AWS platform issues to [AWS Security](https://aws.amazon.com/security/vulnerability-reporting/). Report issues in this repository through [SECURITY.md](SECURITY.md).

## Repository layout

Present:

```text
.
├── .editorconfig
├── .github
│   ├── CODEOWNERS
│   ├── ISSUE_TEMPLATE
│   │   ├── bug.yml
│   │   ├── config.yml
│   │   └── feature.yml
│   ├── dependabot.yml
│   ├── pull_request_template.md
│   └── workflows
│       └── pr-ci.yml
├── .gitignore
├── .pre-commit-config.yaml
├── .tflint.hcl
├── bootstrap
│   └── state-backend       # remote state bucket, KMS key, access logs
├── CONTRIBUTING.md
├── detection               # delegated admin registration and the billing alarm
├── docs
│   ├── github-environments.md
│   ├── github-oidc-workflow.md
│   └── root-account-lockdown.md
├── envs
│   └── security            # organization trail, GuardDuty, Access Analyzer
├── github-oidc             # GitHub OIDC provider and dev plan/deploy roles
├── github-oidc-prod        # prod deploy role, environment:prod only
├── modules
│   └── github-oidc-roles   # shared OIDC provider and role logic
├── identity-center         # permission sets, groups, and assignments
├── LICENSE
├── organization            # organization, OUs, and member accounts
├── README.md
├── scps                    # SCP guardrails and offline tests
└── SECURITY.md
```

Planned, and created by the milestone that fills them:

```text
docs/                       # threat model still belongs to milestone 11
```

`.terraform.lock.hcl` files are committed next to the configuration that selects providers. State, `.terraform/` directories, plans, and `*.tfvars` are ignored. See [.gitignore](.gitignore).

## Prerequisites

- An AWS account you control, which will become the Organizations management account.
- Root lockdown complete or in progress, using [docs/root-account-lockdown.md](docs/root-account-lockdown.md).
- Two phishing-resistant MFA devices for root (FIDO2 security keys or passkeys), stored apart from each other.
- A password manager for the root password.
- Terraform 1.10 or later (the S3 lockfile needs it), AWS CLI v2, and Git.
- An SSO session or assumed-role admin profile for applies from the management account. The root user is the wrong credential for those applies.
- Three email addresses that can receive mail and are not already AWS accounts, one each for Security, Dev, and Prod.
- Admin access to this GitHub repository, so the OIDC trust, the `prod` environment, and branch protection can be configured.
- No IAM user and no access keys. Do not create either one to unblock Terraform.

Identity Center arrives in a later milestone. The state-backend and organization applies use a short-lived management-account session.

## Deployment

### Bootstrap the state backend

This is the one root module that starts on local state. The bucket does not exist until the first apply. Use an SSO session or an assumed-role admin profile. Do not use the root user, and do not create access keys. The module README has the migration and recovery detail: [bootstrap/state-backend/README.md](bootstrap/state-backend/README.md).

```bash
export AWS_PROFILE=your-admin-profile
cd bootstrap/state-backend
cp terraform.tfvars.example terraform.tfvars
```

Edit `terraform.tfvars`. Choose a globally unique `name_prefix` and the `aws_region`.

```bash
terraform init -backend=false
terraform plan -out=tfplan
terraform apply tfplan
```

To move this module's own state into the bucket afterwards:

```bash
umask 077
terraform output -raw backend_config_hcl > backend.hcl
cat > backend.tf <<'EOF'
terraform {
  backend "s3" {}
}
EOF
terraform init -migrate-state -backend-config=backend.hcl
terraform state pull >/dev/null
rm -f terraform.tfstate terraform.tfstate.backup tfplan
```

`backend.hcl` contains the KMS key ARN, and that ARN contains the account ID. It is gitignored. Keep it in a password manager, not in a pull request. Later root modules copy [backend.hcl.example](bootstrap/state-backend/backend.hcl.example) and set their own `key`.

### Create the organization

After the state bucket exists, apply the organization from the management account with the same kind of SSO session or assumed-role admin profile. Account creation is slow, and this module will not close an account. The module README has the timeout, the role, and the closure notes: [organization/README.md](organization/README.md).

```bash
export AWS_PROFILE=your-admin-profile
cd organization
cp terraform.tfvars.example terraform.tfvars
cp backend.hcl.example backend.hcl
```

Edit `terraform.tfvars` with three unique email addresses. Edit `backend.hcl` from the state-backend outputs and keep the key `organization/terraform.tfstate`.

```bash
terraform init -backend-config=backend.hcl
terraform plan -out=tfplan
terraform apply tfplan
```

### Attach the guardrails

After the organization exists, attach the service control policies from the management account with the same kind of session. The first attachment is Workloads-Dev only. The module README has the policy list, the 5120-character ceiling, and the rollout: [scps/README.md](scps/README.md).

```bash
export AWS_PROFILE=your-admin-profile
cd scps
cp terraform.tfvars.example terraform.tfvars
cp backend.hcl.example backend.hcl
```

Edit `terraform.tfvars`. Set `allowed_regions`, and set `attach_ou_ids.workloads_dev` from `terraform -chdir=../organization output organizational_unit_ids`. Edit `backend.hcl` from the state-backend outputs and keep the key `scps/terraform.tfstate`.

```bash
terraform init -backend=false
terraform test
terraform init -backend-config=backend.hcl
terraform plan -out=tfplan
terraform apply tfplan
```

`terraform test` does not need AWS. Run it before the plan.

### Assign permission sets

After the organization and the Dev SCP attachment exist, create the Identity Center instance in the console if it is not already there, set MFA, and apply the DevPowerUser boundary in each workload account that will receive that set. Then apply this root from the management account or the delegated admin account. The module README has the sets, the boundary, and the MFA settings: [identity-center/README.md](identity-center/README.md).

```bash
export AWS_PROFILE=your-admin-profile
cd identity-center
cp terraform.tfvars.example terraform.tfvars
cp backend.hcl.example backend.hcl
```

Edit `terraform.tfvars`. Replace the placeholder account ids. Edit `backend.hcl` from the state-backend outputs and keep the key `identity-center/terraform.tfstate`.

```bash
terraform init -backend=false
terraform test
terraform init -backend-config=backend.hcl
terraform plan -out=tfplan
terraform apply tfplan
```

### Grant the dev pipeline a role

After Identity Center exists, apply the GitHub OIDC provider in the dev account with a dev admin session. The module README has the trust subjects, the boundary, and the state-bucket grants: [github-oidc/README.md](github-oidc/README.md). The workflow file is still a sketch in [docs/github-oidc-workflow.md](docs/github-oidc-workflow.md). [`.github/workflows/pr-ci.yml`](.github/workflows/pr-ci.yml) does not assume these roles. `deploy_resource_arns` is required. Set it in `terraform.tfvars` before the first plan of this version. `["*"]` matches the previous default.

```bash
export AWS_PROFILE=your-dev-admin-profile
cd github-oidc
cp terraform.tfvars.example terraform.tfvars
cp backend.hcl.example backend.hcl
```

Edit `terraform.tfvars`. Replace the placeholder org, repo, and account values. Edit `backend.hcl` from the state-backend outputs and keep the key `github-oidc/terraform.tfstate`.

```bash
terraform init -backend=false
terraform test
terraform init -backend-config=backend.hcl
terraform plan -out=tfplan
terraform apply tfplan
```

### Grant the prod pipeline a role

After the dev OIDC root exists, apply the prod deploy role in the prod account with a prod admin session. The README has the trust subject, the boundary, and the sequence from merge to STS: [github-oidc-prod/README.md](github-oidc-prod/README.md). Create the GitHub environment `prod` with the settings in [docs/github-environments.md](docs/github-environments.md). There is still no deploy workflow.

```bash
export AWS_PROFILE=your-prod-admin-profile
cd github-oidc-prod
cp terraform.tfvars.example terraform.tfvars
cp backend.hcl.example backend.hcl
```

Edit `terraform.tfvars`. Replace the placeholder org, repo, account, and resource ARNs. Edit `backend.hcl` from the state-backend outputs and keep the key `github-oidc-prod/terraform.tfstate`.

```bash
terraform init -backend=false
terraform test
terraform init -backend-config=backend.hcl
terraform plan -out=tfplan
terraform apply tfplan
```

### Turn on detective controls

After the organization exists, apply the Security account once so the log bucket and the GuardDuty detector exist, then register that account from the management account, then apply the Security account again with organization resources turned on. Both sessions are SSO admin sessions. Neither is the root user. The READMEs have the order, the cost notes, and the billing confirmation: [envs/security/README.md](envs/security/README.md) and [detection/README.md](detection/README.md).

```bash
export AWS_PROFILE=your-security-admin-profile
cd envs/security
cp terraform.tfvars.example terraform.tfvars
cp backend.hcl.example backend.hcl
```

Edit `terraform.tfvars`. Replace the placeholder account IDs, organization ID, and bucket ARNs. Leave `create_organization_resources` false. Edit `backend.hcl` and keep the key `envs/security/terraform.tfstate`.

```bash
terraform init -backend=false
terraform test
terraform init -backend-config=backend.hcl
terraform plan -out=tfplan
terraform apply tfplan
```

Then, from the management account:

```bash
export AWS_PROFILE=your-management-admin-profile
cd ../detection
cp terraform.tfvars.example terraform.tfvars
cp backend.hcl.example backend.hcl
```

Edit `terraform.tfvars`. Replace the placeholder account IDs, the threshold, and the email. Keep the key `detection/terraform.tfstate`.

```bash
terraform init -backend=false
terraform test
terraform init -backend-config=backend.hcl
terraform plan -out=tfplan
terraform apply tfplan
```

Confirm the billing email and turn on Receive Billing Alerts if that lockdown item is still open. Set `create_organization_resources` to true and apply `envs/security` again. Delete the hand-made billing alarm after this one is confirmed, so the address is not notified twice.

### Later milestones

1. Open pull requests for each milestone. Review the plan in the pull request. Do not paste secrets, account IDs, or state into the discussion.
2. Apply non-production changes from the dev deploy role after the OIDC role exists.
3. Apply production from the GitHub environment `prod` after a required reviewer approves the run.

[`.github/workflows/pr-ci.yml`](.github/workflows/pr-ci.yml) is the static check. It does not assume an AWS role and it does not apply. Applies stay manual and local until a later workflow assumes `gha-dev-deploy` or `gha-prod-deploy`. Production approval is a required reviewer on the GitHub environment `prod`.

## Break-glass procedure

This procedure is a placeholder. It is not operational, and there is no break-glass role yet. Milestone 5 can exempt an IAM role ARN from the region restriction and from the security-service deny. That role is not created here. Milestone 6 adds a one-hour Admin permission set for management and break-glass use. The console MFA requirement and the rest of this procedure are still ahead.

Milestone 11 replaces this section with the real procedure. That write-up will define:

- The conditions that justify break-glass (Identity Center unavailable, deploy role unusable, SCP blocking remediation), and the conditions that do not.
- Who holds the password and who holds MFA, when more than one operator exists.
- The maximum session length and the ticket or notification required before use.
- How the session is identified in CloudTrail afterward.
- How credentials are rotated and how the incident is closed.

Until Identity Center exists, the only emergency credential is the management-account root user. Use it only for tasks that require root, then sign out. The lockdown checklist is the control on that credential. Milestones 2 and 4 apply with a separate short-lived management-account session. Later applies move to the Identity Center permission sets and the OIDC deploy roles.

## Roadmap

- [ ] 1. Root lockdown and repository scaffold
  - [x] Repository scaffold and hygiene
  - [ ] Management-account root lockdown ([checklist](docs/root-account-lockdown.md))
- [x] 2. S3 state backend bootstrap
- [x] 3. Pre-commit hooks (terraform fmt, tflint, gitleaks, checkov)
- [x] 4. Organizations and OUs module
- [x] 5. SCP guardrails module with tests
- [x] 6. IAM Identity Center permission sets
- [x] 7. GitHub OIDC provider and scoped dev deploy role
- [x] 8. Pull-request CI workflow running plan and security scans
- [x] 9. Prod role and approval-gated `production` environment
- [x] 10. Organization CloudTrail, GuardDuty, Access Analyzer, and billing alarm
- [ ] 11. Finished README and threat model

## Working in this repo

Install the local hooks before the first commit. [CONTRIBUTING.md](CONTRIBUTING.md) lists Terraform 1.10 or later, TFLint, Go (for the pinned Gitleaks and actionlint builds), the `pre-commit` commands, and the status checks to require on `main`.

Use the issue forms for bugs and for features or tasks. Pull requests follow [.github/pull_request_template.md](.github/pull_request_template.md). Commit messages follow [Conventional Commits](https://www.conventionalcommits.org/). Report vulnerabilities through [SECURITY.md](SECURITY.md), not through a public issue.

[MIT License](LICENSE). Copyright Tyler Pearson 2026.
