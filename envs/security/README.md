# Security account

Organization CloudTrail, GuardDuty, and IAM Access Analyzer in the **Security account**. Apply it with an SSO admin session in that account. Do not use the root user. Do not use the SecurityAudit permission set. That set is read-only.

This root does not create the organization and does not turn trusted access on. [`organization`](../../organization) already did that. [`detection`](../../detection) registers this account as the delegated administrator. Apply that root before the second apply of this one.

State is stored in the bucket from [bootstrap/state-backend](../../bootstrap/state-backend), at `envs/security/terraform.tfstate`, with `use_lockfile = true`.

```mermaid
flowchart LR
  mgmt[Management account]
  sec[Security account]
  mgmt -->|delegated admin| sec
  sec --> trail[Organization trail]
  trail --> bucket[S3 log bucket, SSE-KMS]
  sec --> gd[GuardDuty]
  sec --> aa[Access Analyzer]
```

`333333333333` stands in for the Security account. `111111111111` stands in for the management account. `o-exampleorg1` stands in for the organization. None of those values are real.

## Apply order

1. Apply [organization](../../organization) and [scps](../../scps). The Security OU can take the guardrails before or after this root. The denies block turning these services off. They do not block creating them.
2. Apply this root once with `create_organization_resources = false`. That creates the log bucket, the key, and the GuardDuty detector.
3. Apply [detection](../../detection) in the management account. Enable billing alerts and confirm the email before you rely on the alarm.
4. Set `create_organization_resources = true` and apply this root again. That creates the organization trail, the GuardDuty organization configuration, and the external-access analyzer.

```bash
export AWS_PROFILE=your-security-admin-profile
cd envs/security
cp terraform.tfvars.example terraform.tfvars
cp backend.hcl.example backend.hcl
```

Edit `terraform.tfvars`. Replace the placeholder account IDs, the organization ID, and the state bucket ARNs. Keep `create_organization_resources` false for the first apply. Edit `backend.hcl` from the state-backend outputs and keep the key `envs/security/terraform.tfstate`.

```bash
terraform init -backend=false
terraform test
terraform init -backend-config=backend.hcl
terraform plan -out=tfplan
terraform apply tfplan
```

## Trail

The trail is an organization trail in this account, multi-region, with global service events and log file validation. Logs go to a dedicated bucket encrypted with a customer-managed key. Rotation is on. The bucket blocks public access, denies non-TLS requests, and denies a PutObject whose encryption header is not `aws:kms`. Default encryption uses the trail key. Versioning is on. Objects expire after `log_retention_days` (365 by default).

Server access logs for that bucket go to a second bucket with SSE-S3. S3 cannot deliver those logs to an SSE-KMS bucket. The access-log bucket does not log to itself.

CloudTrail is allowed to write only under the organization prefix and the two account prefixes, and only when `aws:SourceArn` is this trail and `aws:SourceAccount` is this account. `aws:SourceOrgID` is not required on those statements. CloudTrail's documented condition for log delivery is `aws:SourceArn`. Requiring a condition CloudTrail does not send would stop the trail from writing.

Management events are on for the organization. S3 data events are limited to the Terraform state bucket and its access-log bucket. Data events are not enabled on this trail's own bucket. That would record every log write and grow without a bound.

The key policy lets CloudTrail encrypt when the encryption context is this trail. Principals in this account decrypt only through S3 and only for this bucket. Administration of the key is delegated to IAM in this account. A key policy cannot name the key ARN on `PutKeyPolicy`.

## GuardDuty

The detector is created on the first apply, before this account is the delegated administrator. After delegation, the organization configuration sets `auto_enable_organization_members` to `ALL`, so a new member account is enrolled.

S3 protection is on. It is not the same control as the CloudTrail data events above. GuardDuty S3 protection analyzes S3 data events in every enrolled account, and AWS charges per million of those events. The state buckets are quiet. A workload account that writes a large number of objects will not be. Set `enable_s3_protection` to false before that happens if the charge is not worth the findings.

These plans stay off. They are not useful in an account layout that has no clusters, no volumes to scan, and no application runtime yet, and each one adds its own charge:

- EKS audit logs
- EBS malware protection
- RDS login events
- Lambda network logs
- Runtime monitoring

Findings publish every six hours.

## Access Analyzer

The external-access analyzer is organization-wide. It reports resources shared outside the organization.

The unused-access analyzer is off. Turn it on with `enable_unused_access_analyzer` only if you accept the charge, which is per IAM role analyzed per month across the organization. The age threshold defaults to 90 days.

## Why this is not modules/security-baseline

The planned layout was one module for every detective control. The trail, GuardDuty, and the analyzer have to be created in the Security account. The billing metric and the delegated-administrator APIs have to be called in the management account. One module would need two providers and one state for both accounts. This repository keeps one account and one state key per root, for the same reason the SCP root is not in the organization state. The management half is [`detection`](../../detection).
