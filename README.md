# aws-iam-foundation

Secure AWS identity foundation, built with Terraform and operated from this repository.

The design uses AWS Organizations, IAM Identity Center for people, and GitHub Actions OpenID Connect (OIDC) for automation. There are no IAM users and no long-lived access keys. Preventive guardrails are service control policies (SCPs). Detective controls (an organization CloudTrail, GuardDuty, and IAM Access Analyzer) are delegated to a Security account. Terraform state lives in an encrypted, versioned S3 backend with locking.

This repository is that foundation: the organization and its OUs, the SCP guardrails, Identity Center permission sets, the GitHub OIDC roles, the Security-account detectors, and the encrypted state backend. Each piece is its own Terraform root. A root changes AWS only when you apply it. CI checks the code and never applies it.

Complete the [root-account lockdown](docs/root-account-lockdown.md) before the first apply. The [roadmap](#roadmap) is the order the pieces were built. [Deployment](#deployment) is the order to apply them.

## Contents

- [Target architecture](#target-architecture)
- [Architecture decisions](#architecture-decisions)
- [Security model](#security-model)
- [Repository layout](#repository-layout)
- [Prerequisites](#prerequisites)
- [Deployment](#deployment)
- [Break-glass procedure](#break-glass-procedure)
- [Roadmap](#roadmap)
- [Working in this repo](#working-in-this-repo)

## Target architecture

This diagram is what milestones 1 through 10 built. The management account stays in the organization root. Security, Dev, and Prod are one account each, in the OU named on the diagram.

```mermaid
flowchart TB
  engineer[Engineer]
  actions[GitHub Actions]

  engineer -->|"SSO session, MFA"| idc[Identity Center permission sets]
  actions -->|"OIDC, exact sub"| oidc[GitHub OIDC provider]

  idc --> adminPs["Admin, one hour"]
  idc --> auditPs[ReadOnly and SecurityAudit]
  idc --> devPs["DevPowerUser plus boundary"]

  subgraph awsOrg [AWS Organization]
    mgmt[Management account]
    alarm[Billing alarm]
    state["S3 state, SSE-KMS, lockfile"]

    subgraph securityOu [Security OU]
      security[Security account]
    end

    subgraph devOu [Workloads-Dev OU]
      dev[Dev account]
    end

    subgraph prodOu [Workloads-Prod OU]
      prod[Prod account]
    end
  end

  adminPs --> mgmt
  auditPs --> security
  devPs --> dev
  devPs --> prod

  oidc --> planRole[gha-dev-plan]
  oidc --> devRole[gha-dev-deploy]
  oidc --> prodRole[gha-prod-deploy]
  planRole --> devBoundary[GhaDevBoundary]
  devRole --> devBoundary
  prodRole --> prodBoundary[GhaProdBoundary]
  devBoundary --> dev
  prodBoundary --> prod

  mgmt -->|"SCP guardrails"| securityOu
  mgmt -->|"SCP guardrails"| devOu
  mgmt -->|"SCP guardrails"| prodOu

  mgmt -->|"delegated administrator"| security
  security --> detective["Org CloudTrail, GuardDuty, Access Analyzer"]
  alarm --> mgmt

  devRole --> state
  prodRole --> state
```

An engineer signs in through IAM Identity Center and receives a permission set for one account. Admin lasts one hour and is the management-account and break-glass set. ReadOnly and SecurityAudit last four hours. SecurityAudit is for the Security account. DevPowerUser lasts four hours, wears `DevPowerUserBoundary`, and is refused in the management account. MFA is required at the Identity Center sign-in. That setting is in the console, recorded in [ADR-009](docs/adrs.md#adr-009-four-permission-sets-short-admin-sessions-group-assignments).

GitHub Actions assumes a role through OIDC. The trust is `StringEquals` on the whole `sub` claim. `gha-dev-plan` trusts only `repo:ORG/REPO:pull_request`. `gha-dev-deploy` trusts `repo:ORG/REPO:ref:refs/heads/main` and `repo:ORG/REPO:environment:dev`. `gha-prod-deploy` trusts only `repo:ORG/REPO:environment:prod`. The prod subject is minted only after a reviewer approves the GitHub environment named `prod`. The dev plan and deploy roles wear `GhaDevBoundary`. The prod role wears `GhaProdBoundary`. The dev roles live in the dev account. The prod role lives in the prod account. [ADR-010](docs/adrs.md#adr-010-github-oidc-trust-is-an-exact-subject-split-into-plan-and-deploy) and [ADR-012](docs/adrs.md#adr-012-prod-deploy-trusts-only-the-prod-environment) record the subjects.

The management account holds the organization, the SCPs, and Identity Center. The four guardrail policies attach to OUs, starting with Workloads-Dev. They deny leaving the organization, calling AWS as root, creating IAM users or access keys, public S3 ACLs, regions outside the allow list, and disabling CloudTrail, GuardDuty, AWS Config, or Access Analyzer. SCPs do not apply to the management account. Workloads stay in the workload accounts. [ADR-004](docs/adrs.md#adr-004-scps-are-guardrails) and [ADR-008](docs/adrs.md#adr-008-guardrails-are-a-separate-root-attached-to-ous-and-tested-offline) record that split.

The management account registers the Security account as delegated administrator. The organization trail, GuardDuty, and the external-access analyzer then run in the Security account. The billing alarm stays in the management account, in us-east-1, because that is where `EstimatedCharges` is published. [ADR-013](docs/adrs.md#adr-013-detective-controls-are-two-roots-one-per-account) records the two roots.

Terraform state lives in an S3 bucket in the management account. The bucket is versioned, blocks public access, and is encrypted with a customer-managed key that rotates. Locking is the S3 lockfile (`use_lockfile`). A second bucket holds server access logs with SSE-S3. The organization trail records data events for both buckets. The dev and prod deploy roles can reach that state. The bootstrap apply is a local admin session, described under [Deployment](#deployment).

## Architecture decisions

These decisions are accepted and implemented. The full text of each one is in [docs/adrs.md](docs/adrs.md).

| ID | Decision | Implemented by |
| --- | --- | --- |
| [ADR-001](docs/adrs.md#adr-001-people-use-identity-center) | People use Identity Center. No IAM users or access keys. | [identity-center](identity-center), [root lockdown](docs/root-account-lockdown.md) |
| [ADR-002](docs/adrs.md#adr-002-automation-uses-github-oidc) | Automation uses GitHub OIDC. No static AWS credentials in workflows. | [github-oidc](github-oidc), [github-oidc-prod](github-oidc-prod) |
| [ADR-003](docs/adrs.md#adr-003-three-top-level-ous) | Three top-level OUs: Security, Workloads-Dev, and Workloads-Prod. | [organization](organization) |
| [ADR-004](docs/adrs.md#adr-004-scps-are-guardrails) | SCPs deny dangerous actions. Grants stay in identity policies. | [scps](scps) |
| [ADR-005](docs/adrs.md#adr-005-remote-state-is-encrypted-versioned-and-locked-with-an-s3-lockfile) | Remote state is encrypted, versioned, and locked with an S3 lockfile. | [bootstrap/state-backend](bootstrap/state-backend) |
| [ADR-006](docs/adrs.md#adr-006-detective-controls-live-in-the-security-account) | Detective controls use a delegated admin in the Security account. | [envs/security](envs/security), [detection](detection) |
| [ADR-007](docs/adrs.md#adr-007-member-accounts-are-created-here-and-closed-by-hand) | Member accounts are created here and closed by hand. | [organization](organization) |
| [ADR-008](docs/adrs.md#adr-008-guardrails-are-a-separate-root-attached-to-ous-and-tested-offline) | Guardrails are a separate root, attached to OUs, and tested offline. | [scps](scps) |
| [ADR-009](docs/adrs.md#adr-009-four-permission-sets-short-admin-sessions-group-assignments) | Four permission sets, short Admin sessions, and group assignments. | [identity-center](identity-center) |
| [ADR-010](docs/adrs.md#adr-010-github-oidc-trust-is-an-exact-subject-split-into-plan-and-deploy) | GitHub OIDC trust is an exact subject, split into plan and deploy. | [github-oidc](github-oidc) |
| [ADR-011](docs/adrs.md#adr-011-pull-request-ci-is-static-and-does-not-use-pull_request_target) | Pull-request CI is static and does not use `pull_request_target`. | [pr-ci.yml](.github/workflows/pr-ci.yml) |
| [ADR-012](docs/adrs.md#adr-012-prod-deploy-trusts-only-the-prod-environment) | The prod deploy role trusts only the `prod` environment. | [github-oidc-prod](github-oidc-prod) |
| [ADR-013](docs/adrs.md#adr-013-detective-controls-are-two-roots-one-per-account) | Detective controls are two roots, one per account. | [envs/security](envs/security), [detection](detection) |

## Security model

This is the STRIDE-lite model for the foundation as built. Each row names a threat to this repository and the control that addresses it. Residual risk is the part that stays with the owner, or that this repository does not implement. Workload application security stays out of scope, as noted at the end.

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

| Category | Threat | Control | Residual risk |
| --- | --- | --- | --- |
| Spoofing | Another repository, or a wildcard `sub`, assumes a deploy role. | Trust is `StringEquals` on the full subject, and a wildcard fails the plan. See [modules/github-oidc-roles](modules/github-oidc-roles) and [ADR-010](docs/adrs.md#adr-010-github-oidc-trust-is-an-exact-subject-split-into-plan-and-deploy). | The org and repo are typed into gitignored tfvars. A typo that names the wrong repository is a real trust. |
| Spoofing | A fork pull request, or `pull_request_target`, runs untrusted code with a deploy token or a write-capable GitHub token. | `gha-dev-plan` trusts only `pull_request` and is read-only, the deploy roles do not trust pull requests, and CI uses `pull_request` with no AWS credentials and never `pull_request_target`. See [ADR-011](docs/adrs.md#adr-011-pull-request-ci-is-static-and-does-not-use-pull_request_target) and [pr-ci.yml](.github/workflows/pr-ci.yml). | A maintainer can still approve Actions on a fork, and that run cannot assume a deploy role. A later deploy workflow must keep the same event. |
| Spoofing | Someone assumes the prod role without a review. | `gha-prod-deploy` trusts only `repo:ORG/REPO:environment:prod`, and that environment requires `@Rekkie19`, allows `main` only, and blocks self-review once a second reviewer exists. See [ADR-012](docs/adrs.md#adr-012-prod-deploy-trusts-only-the-prod-environment) and [github-environments.md](docs/github-environments.md). | The environment is created by hand. Until those settings exist, GitHub will not mint the subject and the role cannot be assumed. |
| Tampering | Someone overwrites or publishes the Terraform state. | The state bucket uses a rotating customer-managed key, versioning, Block Public Access, TLS, and a deny for uploads that name another key, and the trail records data events for that bucket and its access-log bucket. See [bootstrap/state-backend](bootstrap/state-backend) and [ADR-005](docs/adrs.md#adr-005-remote-state-is-encrypted-versioned-and-locked-with-an-s3-lockfile). | The bucket is single-region, and a principal who can already write the key can still change state. `GhaProdBoundary` denies deleting state object versions, and the dev boundary does not. |
| Tampering | A pull request changes an SCP, a trust policy, or a workflow and merges without review. | [CODEOWNERS](.github/CODEOWNERS) names `@Rekkie19` on every path, and CI runs fmt, validate, TFLint, `terraform test`, Gitleaks, Checkov, Trivy, actionlint, and zizmor. SCP documents are tested offline in [scps/tests](scps/tests). | Branch protection is set by hand, and CODEOWNERS does nothing until a ruleset requires code-owner review. The check names are under [Deployment](#deployment). |
| Tampering | Two applies write the same state at once. | Every remote root sets `use_lockfile = true`, so Terraform writes a `.tflock` object and uses S3 conditional writes. | Clear a stuck lock by deleting that object after the other apply has stopped. Noncurrent lock versions expire after 90 days. |
| Repudiation | A root sign-in, a deploy-role session, or a production approval leaves no record. | The organization trail is multi-region, includes global service events, validates log files, and uses a customer-managed key, and GitHub records the prod environment review in the deployment history. See [cloudtrail.tf](envs/security/cloudtrail.tf) and [ADR-013](docs/adrs.md#adr-013-detective-controls-are-two-roots-one-per-account). | The trail stays in S3, and there is no CloudWatch alarm for root sign-in. The console's recent root activity is the check, as [root-account-lockdown.md](docs/root-account-lockdown.md) says. |
| Repudiation | Someone disables the trail, or changes a log object, and the gap is invisible. | Log file validation is on, and `foundation-deny-disable-security-services` plus `GhaDevBoundary`, `GhaProdBoundary`, and `DevPowerUserBoundary` deny stopping or deleting the trail, GuardDuty, AWS Config, and Access Analyzer. See [scps/policies.tf](scps/policies.tf). | SCPs do not apply to the management account, so an Admin session there can still change the delegated admin. The exempt principal list can skip the security-service deny in member accounts. |
| Information disclosure | The state bucket, a plan, or a tfvars file leaks account IDs, the KMS key ARN, or resource names. | The bucket blocks public access and denies non-TLS reads, and sensitive outputs are marked sensitive. `*.tfvars`, `backend.hcl`, plans, and state are gitignored, examples use placeholders, and Gitleaks scans full history. | Anything pushed to a public branch stays public, and state still contains resource identifiers. Do not paste a plan or `terraform output` into a pull request. |
| Information disclosure | A pull-request log or a fork job prints credentials. | [pr-ci.yml](.github/workflows/pr-ci.yml) has no secrets, no OIDC permission, and no AWS role, and the prod role ARN is a GitHub environment variable rather than a repository variable, so pull-request jobs cannot read it. See [github-environments.md](docs/github-environments.md). | A future deploy workflow that prints `terraform output` or a plan will show resource names. Keep that job off `pull_request`. |
| Information disclosure | A workload account shares a bucket or a role with an outsider and nobody notices. | The organization external-access analyzer runs in the Security account. See [access_analyzer.tf](envs/security/access_analyzer.tf). | The unused-access analyzer is off, and this repository does not page on findings. A person with SecurityAudit reviews them. |
| Denial of service | An SCP blocks the change that would repair an account. | Attachments start on Workloads-Dev, only the region and security-service denies accept a role ARN exemption, and leaving the organization, root calls, IAM users, access keys, and public ACLs have no exemption. Admin in the management account can change the SCP because SCPs do not apply there; see [ADR-008](docs/adrs.md#adr-008-guardrails-are-a-separate-root-attached-to-ous-and-tested-offline) and [Break-glass procedure](#break-glass-procedure). | A bad policy can still be attached to every OU at once if every OU id is filled in on the first apply. The example attaches Dev only. |
| Denial of service | The trail or GuardDuty is turned off, or a new account never enrolls. | The SCP and the boundaries deny the disable APIs, and GuardDuty sets `auto_enable_organization_members` to `ALL`. See [guardduty.tf](envs/security/guardduty.tf). | The management account is outside the SCP. S3 protection is billed per million events in every enrolled account, so turn it off before a busy account makes that charge a surprise. |
| Denial of service | A mistake during bootstrap spends money before anyone looks. | [detection](detection) alarms on `AWS/Billing` `EstimatedCharges` in us-east-1 and publishes to an encrypted SNS topic, and the hand-made lockdown alarm covers the gap before that apply. See [ADR-006](docs/adrs.md#adr-006-detective-controls-live-in-the-security-account). | Receive Billing Alerts is a console checkbox, the email must be confirmed, and the threshold lives in tfvars. Two alarms on the same address notify twice until the hand-made one is deleted. |
| Elevation of privilege | A deploy role or DevPowerUser creates an IAM user, an access key, or a role that can pass a wider role. | This foundation creates no IAM users, SCPs deny `iam:CreateUser` and access keys, deploy-role `iam:PassRole` is an explicit ARN list, and DevPowerUser denies roles that lack `DevPowerUserBoundary`. See [dev-power-user-boundary.json](identity-center/boundary/dev-power-user-boundary.json) and [ADR-010](docs/adrs.md#adr-010-github-oidc-trust-is-an-exact-subject-split-into-plan-and-deploy). | `deploy_resource_arns` has no default, and the owner can still set it to `["*"]` in tfvars. Prod refuses an empty list, and the same wildcard choice is available there. |
| Elevation of privilege | Root credentials or a root access key become a standing admin path. | Root lockdown requires a unique password, two phishing-resistant MFA devices, and no access keys, SCPs deny root calls in member accounts, and applies use an SSO or assumed-role admin session. See [root-account-lockdown.md](docs/root-account-lockdown.md) and [ADR-001](docs/adrs.md#adr-001-people-use-identity-center). | The management-account root is outside the SCP, and removing member-account root credentials is still the manual centralized-root step. A stolen hardware key plus the password is still root. |
| Elevation of privilege | Someone edits a trust policy or a workflow and grants themselves a wider subject. | Terraform validates the subjects, and CI plus CODEOWNERS review the change. Prod still needs the environment approval after the trust is correct. | A direct push to `main` skips the pull request if branch protection is off. Turn the checks on before the first real apply. |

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
│   ├── adrs.md
│   ├── github-environments.md
│   ├── github-oidc-workflow.md
│   └── root-account-lockdown.md
├── envs
│   └── security            # organization trail, GuardDuty, Access Analyzer
├── github-oidc             # GitHub OIDC provider and dev plan/deploy roles
│   └── modules
│       └── gha-dev-boundary
├── github-oidc-prod        # prod deploy role, environment:prod only
│   └── modules
│       └── gha-prod-boundary
├── identity-center         # permission sets, groups, and assignments
│   └── modules
│       └── dev-power-user-boundary
├── LICENSE
├── modules
│   └── github-oidc-roles   # shared OIDC provider and role logic
├── organization            # organization, OUs, and member accounts
├── README.md
├── scps                    # SCP guardrails and offline tests
└── SECURITY.md
```

`.terraform.lock.hcl` files are committed next to the configuration that selects providers. State, `.terraform/` directories, plans, and `*.tfvars` are ignored. See [.gitignore](.gitignore). The threat model, the break-glass procedure, and the deploy order are in this README.

## Prerequisites

- An AWS account you control, which will become the Organizations management account.
- Root lockdown complete or in progress, using [docs/root-account-lockdown.md](docs/root-account-lockdown.md).
- Two phishing-resistant MFA devices for root (FIDO2 security keys or passkeys), stored apart from each other.
- A password manager for the root password.
- Terraform 1.10 or later (the S3 lockfile needs it), AWS CLI v2, and Git.
- An SSO session or assumed-role admin profile for each account you apply in. The root user is the wrong credential for those applies.
- Three email addresses that can receive mail and are not already AWS accounts, one each for Security, Dev, and Prod.
- Admin access to this GitHub repository, so the OIDC trust, the `prod` environment, and branch protection can be configured.
- No IAM user and no access keys. Do not create either one to unblock Terraform.

The state-backend and organization applies use a short-lived management-account session. After Identity Center exists, later applies use an SSO permission set in the account that owns the root.

## Deployment

Apply the roots in this order. Each apply uses an SSO session or an assumed-role admin profile in the account named on that step. The root user is never that session. Copy `terraform.tfvars.example` and `backend.hcl.example`, edit them locally, and leave the real values gitignored. Run `terraform test` before the plan wherever a root has tests. The commands below are the same sequence.

1. [`bootstrap/state-backend`](bootstrap/state-backend), in the management account, on local state. Migrate that state into the bucket when the bucket exists.
2. [`organization`](organization), in the management account. State key `organization/terraform.tfstate`.
3. [`scps`](scps), in the management account. State key `scps/terraform.tfstate`. Attach Workloads-Dev first.
4. [`identity-center/modules/dev-power-user-boundary`](identity-center/modules/dev-power-user-boundary) in each workload account that will receive DevPowerUser, then [`identity-center`](identity-center) from the management account. State key `identity-center/terraform.tfstate`.
5. [`github-oidc`](github-oidc), in the dev account. State key `github-oidc/terraform.tfstate`.
6. [`github-oidc-prod`](github-oidc-prod), in the prod account, after the GitHub environment `prod` exists. State key `github-oidc-prod/terraform.tfstate`.
7. [`envs/security`](envs/security), in the Security account, with `create_organization_resources` false. State key `envs/security/terraform.tfstate`.
8. [`detection`](detection), in the management account, in us-east-1. State key `detection/terraform.tfstate`.
9. [`envs/security`](envs/security) again, with `create_organization_resources` true.

Then complete the [repository settings and the post-apply checks](#repository-settings-and-post-apply-checks).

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

### Apply the DevPowerUser boundary

After the organization and the Dev SCP attachment exist, create the Identity Center instance in the console if it is not already there, and set MFA. Then apply the boundary in each workload account that will receive DevPowerUser. Identity Center looks the policy up by name in the target account, and the assignment fails if the policy is missing. The module README is [identity-center/modules/dev-power-user-boundary/README.md](identity-center/modules/dev-power-user-boundary/README.md).

This module keeps local state and has no remote backend. Apply it in the dev account, then move that state file aside before you apply it in the prod account. Reusing the same state file would point the second apply at the first account. Do not apply it in the management account, and do not use the root user.

Start this block from the repository root.

```bash
export AWS_PROFILE=your-dev-admin-profile
cd identity-center/modules/dev-power-user-boundary
terraform init
terraform plan -out=tfplan -var='aws_region=us-east-1'
terraform apply tfplan
mv terraform.tfstate terraform.tfstate.dev
```

Repeat the same commands with `AWS_PROFILE=your-prod-admin-profile`, and move that state file aside too if you will apply again. Keep each state file. If Terraform also wrote `terraform.tfstate.backup`, move that file with the state. The policy name must stay `DevPowerUserBoundary`.

### Assign permission sets

After the boundary exists in each workload account, apply the Identity Center root from the management account or the delegated admin account. The module README has the sets, the boundary, and the MFA settings: [identity-center/README.md](identity-center/README.md).

Start this block from the repository root.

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

Confirm the billing email and turn on Receive Billing Alerts if that lockdown item is still open. Then switch back to the Security account. Do not run this second apply with the management profile.

```bash
export AWS_PROFILE=your-security-admin-profile
cd ../envs/security
```

In `terraform.tfvars`, set `create_organization_resources = true`. Then plan and apply:

```bash
terraform plan -out=tfplan
terraform apply tfplan
```

Delete the hand-made billing alarm after this one is confirmed, so the address is not notified twice.

### Repository settings and post-apply checks

These are manual. Nothing in this repository turns them on, and CI has no AWS credentials and no deploy workflow.

**Branch protection on `main`.** Require a pull request, require review from code owners, and require these status checks. The names are the job names in [`.github/workflows/pr-ci.yml`](.github/workflows/pr-ci.yml), including the matrix label. [CONTRIBUTING.md](CONTRIBUTING.md) is the same list.

- `fmt`
- `terraform (state-backend)`
- `terraform (organization)`
- `terraform (scps)`
- `terraform (identity-center)`
- `terraform (dev-power-user-boundary)`
- `terraform (github-oidc)`
- `terraform (gha-dev-boundary)`
- `terraform (github-oidc-roles)`
- `terraform (github-oidc-prod)`
- `terraform (gha-prod-boundary)`
- `terraform (security)`
- `terraform (detection)`
- `gitleaks`
- `checkov`
- `trivy`
- `actionlint`
- `zizmor`

**GitHub environment `prod`.** Create it in the repository settings with the name `prod`. A name of `production` does not match the trust policy. Required reviewer `@Rekkie19`. Prevent self-review. Deployment branches limited to `main`. Set the environment variable `AWS_PROD_DEPLOY_ROLE_ARN` to the prod role ARN. That value is a variable, not a secret, and it stays off repository variables so pull-request jobs cannot read it. The full list is [docs/github-environments.md](docs/github-environments.md). There is still no workflow that assumes the role. [docs/github-oidc-workflow.md](docs/github-oidc-workflow.md) is the sketch.

Enabling "Prevent self-review" with `@Rekkie19` as the sole required reviewer will block you from approving your own deployments. If you are working solo, either add a second reviewer or leave "Prevent self-review" unchecked until a second maintainer joins.

**Identity Center.** In the console, require MFA on every sign-in, with authenticator apps or security keys. Confirm the Admin assignment is the group you intend, and that DevPowerUser is not assigned in the management account.

**Billing and detection.** In the management account, Billing preferences, turn on Receive Billing Alerts. Confirm the SNS email subscription for the alarm in [`detection`](detection). After that alarm has fired a test or you have seen it in CloudWatch, delete the hand-made alarm from root lockdown so the same address is not notified twice. In the Security account, read the GuardDuty S3 protection cost before a workload account starts generating a lot of S3 events. S3 protection is on by default and is billed per million events in every enrolled account. The other GuardDuty plans stay off. The unused-access analyzer stays off unless you set the flag.

**Member-account roots.** After the organization exists, enable centralized root access and remove member-account root credentials, as [docs/root-account-lockdown.md](docs/root-account-lockdown.md) describes.

Day-to-day changes still go through a pull request. Review the plan in the pull request. Do not paste secrets, account IDs, or state into the discussion. [`.github/workflows/pr-ci.yml`](.github/workflows/pr-ci.yml) is the static check. It does not assume an AWS role and it does not apply. A non-production apply can use `gha-dev-deploy` only after a workflow exists that assumes it. A production apply uses `gha-prod-deploy` only from the GitHub environment `prod`, after the required reviewer approves the run. Until those workflows exist, applies stay on the SSO sessions in the order above.

## Break-glass procedure

Break-glass is a short, recorded exception. The standing path is an Identity Center permission set for people and a GitHub OIDC role for automation. There is no separate break-glass role. The one-hour Admin permission set is the break-glass session. Root is the last resort, and only for a task AWS documents as requiring root, or when Identity Center itself cannot be used. The control on that credential is the [root-account lockdown checklist](docs/root-account-lockdown.md). Keep that checklist as a manual list. Do not paste evidence from it into git.

### When it is justified

Use break-glass when one of these is true:

- Identity Center is unavailable and the change cannot wait.
- The deploy role cannot be assumed and the change cannot wait for a fix to the trust or the workflow.
- An SCP in a member account is blocking the remediation, and the repair is a change to that SCP from the management account.
- The task is one that [requires the root user](https://docs.aws.amazon.com/IAM/latest/UserGuide/id_root-user.html#root-user-tasks).

A normal Terraform apply, a wish to skip the prod reviewer, reading logs, or a slow pull request are not break-glass. Read logs with ReadOnly or SecurityAudit. Change an SCP with the Admin set, in the open, and then return to the usual path.

### Who can use it

The repository owner, and anyone assigned the Admin group in Identity Center. Admin is `AdministratorAccess` for one hour, from [`identity-center`](identity-center). It is intended for the management account and for this procedure.

The root password stays in a password manager. The MFA devices are phishing-resistant hardware keys or passkeys, two of them, stored apart. When a second operator exists, one person does not hold both the password and every MFA device. That split is in the lockdown checklist.

The SCP exemption list can name an IAM role ARN for the region restriction and for the security-service deny. This repository does not create that role. Do not invent one during an incident.

### How to sign in

1. Prefer the Admin permission set. Sign in through IAM Identity Center with MFA. Pick the management account, or the member account that holds the resource, and the Admin set. The session lasts one hour. SCPs still apply in member accounts. They do not apply in the management account.
2. Use the management-account root user only when step 1 cannot do the task. Sign in with the hardware MFA device, in a private browser session, and confirm the account name before you change anything. Sign out when the task is done. Do not create an access key.

### During the session

Write down the reason, the account, the principal, and the start time in a private note before you change anything. That note stays out of this repository.

Change only what the incident requires. Do not create an IAM user, an access key, or a standing admin role. Do not stop or delete CloudTrail, GuardDuty, or Access Analyzer. Do not widen an OIDC subject to get the deploy role working. Do not commit tfvars, state, a plan, or an account ID.

Leave the session at one hour. Sign out when the change is made. If the repair is an SCP or a trust policy, put the same change in a pull request so the next apply does not revert it.

### How to detect and review it

The organization trail in [`envs/security`](envs/security) records management events in every region, including global service events, with log file validation. Look up the principal and the time window in that trail. In the Security account, review GuardDuty findings for the same window. The external-access analyzer is the check for a resource that became shared during the session.

A root sign-in is a global event on that trail. This repository does not ship the trail to CloudWatch Logs, so there is no separate root-activity alarm. Also look at recent root activity in the management-account console, as the lockdown checklist says.

If the session also changed GitHub (a workflow, a branch rule, or the `prod` environment), review the GitHub audit log for the same window.

### Rotate credentials and record the incident

If the session was the Admin permission set and the token did not leave the operator's machine, the one-hour expiry is the bound. Sign out. If the token may have been copied, revoke the Identity Center session and remove the person from the Admin group until you know what happened.

If root was used for an unplanned sign-in, confirm the access-key list is still empty, confirm both MFA devices still work, and rotate the root password if the password may have been exposed. Do not create a key to "check" anything.

Record the incident privately: who signed in, why, which account, what changed, what you found in CloudTrail and GuardDuty, and what you rotated. Close the note when that review is done. A planned break-glass that followed this section still gets a note. An unplanned root sign-in is an incident even if nothing was changed.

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
- [x] 9. Prod role and approval-gated `prod` environment
- [x] 10. Organization CloudTrail, GuardDuty, Access Analyzer, and billing alarm
- [x] 11. Finished README and threat model

## Working in this repo

Install the local hooks before the first commit. [CONTRIBUTING.md](CONTRIBUTING.md) lists Terraform 1.10 or later, TFLint, Go (for the pinned Gitleaks and actionlint builds), the `pre-commit` commands, and the status checks to require on `main`.

Use the issue forms for bugs and for features or tasks. Pull requests follow [.github/pull_request_template.md](.github/pull_request_template.md). Commit messages follow [Conventional Commits](https://www.conventionalcommits.org/). Report vulnerabilities through [SECURITY.md](SECURITY.md), not through a public issue.

[MIT License](LICENSE). Copyright Tyler Pearson 2026.
