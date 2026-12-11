# Detection

Delegated administrator registration and the billing alarm. Apply this root in the **management account** with an SSO admin session. Do not use the root user.

This root does not create an organization. Trusted access for CloudTrail, GuardDuty, and IAM Access Analyzer is already on in [`organization`](../organization). These resources only name the Security account as the delegated administrator.

The billing alarm watches `AWS/Billing` / `EstimatedCharges` in **us-east-1**. That metric exists only in the payer account, and only in that region, so this root refuses any other region. It replaces the alarm created by hand during [root lockdown](../docs/root-account-lockdown.md). Leave the hand-made alarm until this one has sent a test and you have confirmed the email. Then delete the hand-made one so the address is not notified twice.

State is stored at `detection/terraform.tfstate`, with `use_lockfile = true`.

```mermaid
flowchart LR
  metric["EstimatedCharges in us-east-1"]
  alarm[CloudWatch alarm]
  topic[SNS topic, SSE-KMS]
  mail[Email subscription]
  metric --> alarm --> topic --> mail
```

`111111111111` stands in for the management account. `333333333333` stands in for the Security account. `billing-alerts@example.com` is not a mailbox.

## Apply order

The Security account must already have a GuardDuty detector. [`envs/security`](../envs/security) creates that detector on its first apply, with `create_organization_resources` still false.

1. Apply this root.
2. In Billing preferences, turn on **Receive Billing Alerts** if the lockdown checklist still has that box open. The alarm has no data until that preference is on.
3. Confirm the SNS subscription from the message AWS sends. The address is not subscribed until that confirmation lands.
4. Set `create_organization_resources = true` in the Security account and apply [`envs/security`](../envs/security) again.

```bash
export AWS_PROFILE=your-management-admin-profile
cd detection
cp terraform.tfvars.example terraform.tfvars
cp backend.hcl.example backend.hcl
```

Edit `terraform.tfvars`. Replace the placeholder account IDs, the threshold, and the email. Edit `backend.hcl` from the state-backend outputs and keep the key `detection/terraform.tfstate`.

```bash
terraform init -backend=false
terraform test
terraform init -backend-config=backend.hcl
terraform plan -out=tfplan
terraform apply tfplan
```

## Billing alarm

The alarm uses Maximum over one six-hour period. Estimated charges are published about every six hours. The threshold is required and has no default. The comparison is greater-than. Missing data does not alarm, so a new account does not page before the first metric point.

The topic is encrypted with a customer-managed key. Rotation is on. CloudWatch may publish only when `aws:SourceArn` is this alarm. SNS may use the key only when `aws:SourceArn` is this topic. The email is a sensitive variable. It is stored in state, which is encrypted, and it is not written into an example as a real address.

## Delegated administrator

| Service | Resource | Account |
| --- | --- | --- |
| CloudTrail | `aws_cloudtrail_organization_delegated_admin_account` | Security account |
| GuardDuty | `aws_guardduty_organization_admin_account` | Security account |
| IAM Access Analyzer | `aws_organizations_delegated_administrator` | Security account |

A plan that sets the Security account ID equal to the management account ID fails. The management account is not the delegated administrator.
