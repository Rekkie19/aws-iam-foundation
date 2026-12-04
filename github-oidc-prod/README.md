# GitHub OIDC, prod

Root module for the GitHub Actions OIDC provider and `gha-prod-deploy` in the **prod workload account**. Apply it with an SSO session or an assumed-role admin profile. Do not use the root user. Do not create access keys.

There is no plan role. The role trusts only `repo:ORG/REPO:environment:prod`. A pull request cannot assume it, and a ref subject cannot assume it. The GitHub environment named `prod` is the approval gate. Settings for that environment are in [docs/github-environments.md](../docs/github-environments.md).

State is stored in the bucket from [bootstrap/state-backend](../bootstrap/state-backend), at `github-oidc-prod/terraform.tfstate`, with `use_lockfile = true`. A person applies this root. The role it creates is for later prod stacks, under `state_key_prefix`, not for this state key.

```mermaid
sequenceDiagram
  participant Main as Merge to main
  participant Dev as Dev apply
  participant Env as GitHub environment prod
  participant OIDC as GitHub OIDC
  participant STS as AWS STS
  participant Role as gha-prod-deploy
  Main->>Dev: Push to main runs the dev apply
  Dev->>Env: Prod job waits on environment prod
  Env-->>Dev: Required reviewer approves
  Dev->>OIDC: Request a token (id-token write)
  OIDC-->>Dev: JWT, aud sts.amazonaws.com, sub environment:prod
  Dev->>STS: AssumeRoleWithWebIdentity
  STS->>Role: StringEquals on aud and the full sub
  STS-->>Dev: Credentials for gha-prod-deploy, one hour
```

The workflow sketch is [docs/github-oidc-workflow.md](../docs/github-oidc-workflow.md). It is not an active workflow. This repository does not deploy from GitHub yet.

`example-org` and `example-repo` are placeholders. For a pipeline on this repository those values are `Rekkie19` and `aws-iam-foundation`. They belong in `terraform.tfvars`, which is gitignored. The role ARN is an environment variable on `prod`, not a secret and not a repository variable that a pull request can read.

`444444444444` stands in for the prod account. `111111111111` stands in for the state account that owns the KMS key. Neither number is a real account.

## Apply order

1. Apply [organization](../organization).
2. Attach [scps](../scps) at least to Workloads-Prod.
3. Apply [identity-center](../identity-center), including MFA in the console.
4. Apply [github-oidc](../github-oidc) in the dev account.
5. Apply this root in the prod account. The prod SCP still applies to this role. `GhaProdBoundary` is created here because this provider is the prod account.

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

Read the role ARN with `terraform output -raw deploy_role_arn` and store it as the environment variable `AWS_PROD_DEPLOY_ROLE_ARN` on the GitHub environment `prod`.

## Role

| Role | Trust `sub` | Session | Identity policy |
| --- | --- | --- | --- |
| `gha-prod-deploy` | `repo:ORG/REPO:environment:prod` | 3600 seconds | `deploy_actions` on `deploy_resource_arns`, plus read/write of state under `state_key_prefix` |

The condition is `StringEquals` on `token.actions.githubusercontent.com:aud` and on the full `sub`. There is no `StringLike`. Validation rejects a wildcard in the org or the repo, and it rejects any suffix other than `environment:prod`. `pull_request` and `ref:` subjects fail that check.

`deploy_actions` defaults to a short read-only list. Replace it with the actions the prod stack uses. `deploy_resource_arns` has no default. An empty list fails validation. Do not set `["*"]` for prod. `iam:PassRole` is not in the action list. `pass_role_arns` adds `iam:PassRole` only for explicit role ARNs, with no wildcard. The default is an empty list, so the role cannot pass a role until that list is filled in.

`aws:SourceIp` is not a useful condition for GitHub-hosted runners. Those addresses are shared and they change. The GitHub environment is the gate.

The role wears `GhaProdBoundary`. The document is [boundary/gha-prod-boundary.json](boundary/gha-prod-boundary.json). It includes the `GhaDevBoundary` denies and adds:

- `kms:ScheduleKeyDeletion` and `kms:DisableKey`
- `cloudtrail:DeleteTrail` and `cloudtrail:StopLogging` (also listed in the inherited security-service deny)
- `s3:DeleteObjectVersion` on every resource, so the role cannot delete a state object version

`Allow *` is the ceiling. A deny-only boundary would leave the role with no effective permissions. `iam:CreateServiceLinkedRole` is not denied.

## State bucket grants

This role gets an identity policy for the state bucket and the state KMS key. The bucket and the key are in the state account. Their resource policies still have to allow the role. This root does not edit [bootstrap/state-backend](../bootstrap/state-backend). After apply, add a bucket statement and a key statement for the role ARN.

Bucket statement, scoped to the prod prefix:

```json
{
  "Sid": "ProdGitHubState",
  "Effect": "Allow",
  "Principal": { "AWS": "ROLE_ARN" },
  "Action": ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"],
  "Resource": "arn:aws:s3:::BUCKET/envs/prod/*"
}
```

Do not grant `s3:DeleteObjectVersion`. The boundary denies it, and the bucket policy should not offer it. The key policy needs `kms:Decrypt`, `kms:Encrypt`, `kms:GenerateDataKey`, and `kms:DescribeKey` for that principal. Keep `kms:ViaService` on the cryptographic actions. Do not grant `kms:ScheduleKeyDeletion` or `kms:DisableKey`.

Do not point `state_key_prefix` at `github-oidc-prod/`. Validation rejects a prefix that covers this root's state key, so the deploy role cannot rewrite the trust policy that it holds. A prefix of `github-oidc/` is rejected for the same reason: it covers `github-oidc-prod/`.

## Shared module

The provider and the role come from [modules/github-oidc-roles](../modules/github-oidc-roles) with `create_plan_role = false` and `prod_trust = true`. The dev root calls the same module and keeps `moved` blocks for its own state. This root is new. It has no `moved` blocks.

## Threats

**Subject spoofing.** GitHub sets `sub`. The caller cannot pick it. This root builds one subject and compares it with `StringEquals`. A plan that changes the suffix away from `environment:prod` fails validation.

**A workflow that names `environment: prod`.** That job can assume this role after the environment protection rules pass. Required reviewers, prevent self-review, and deployment branches limited to `main` are the controls. They are GitHub settings. This module cannot create them.

**`pull_request_target`.** That event runs in the base repository and can mint an OIDC token. It still cannot satisfy `environment:prod` unless the job also names that environment, and the branch rule should refuse every branch except `main`. Do not add a pull request event to the prod job.

**`aws:SourceIp`.** GitHub-hosted runners do not have a stable address. A condition on source IP would fail closed on a good run or would have to allow a range large enough to be useless. Do not add it.
