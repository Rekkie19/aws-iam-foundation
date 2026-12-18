variable "aws_region" {
  type        = string
  description = "Home region for the organization trail, the log bucket, and the KMS key. The trail is still multi-region. Use the same region as the rest of the foundation."

  validation {
    condition     = can(regex("^[a-z]{2}(-[a-z]+)+-[0-9]+$", var.aws_region))
    error_message = "aws_region must look like a commercial AWS region name, for example us-east-1."
  }
}

variable "aws_account_id" {
  type        = string
  description = "Security account ID this root is applied in. A precondition checks it against the caller. Do not commit a real ID."
  sensitive   = true

  validation {
    condition     = can(regex("^[0-9]{12}$", var.aws_account_id))
    error_message = "aws_account_id must be exactly 12 digits."
  }
}

variable "management_account_id" {
  type        = string
  description = "Management account ID. Organization trail objects are also written under this account prefix. Do not commit a real ID."
  sensitive   = true

  validation {
    condition     = can(regex("^[0-9]{12}$", var.management_account_id))
    error_message = "management_account_id must be exactly 12 digits."
  }
}

variable "organization_id" {
  type        = string
  description = "Organization ID, from the organization outputs. Used only to scope the CloudTrail log prefix. Do not commit a real ID."
  sensitive   = true

  validation {
    condition     = can(regex("^o-[a-z0-9]{10,32}$", var.organization_id))
    error_message = "organization_id must look like o- followed by 10 to 32 lowercase letters or digits."
  }
}

variable "name_prefix" {
  type        = string
  description = "Prefix for the CloudTrail bucket, the access-log bucket, the KMS alias, and the trail name. Must be globally unique as an S3 bucket name prefix. Do not embed an account ID."

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{1,20}[a-z0-9]$", var.name_prefix))
    error_message = "name_prefix must be 3-22 characters: lowercase letters, digits, and hyphens, starting and ending with a letter or digit."
  }
}

variable "state_bucket_arn" {
  type        = string
  description = "ARN of the Terraform state bucket. CloudTrail records S3 data events for this bucket only. No wildcard."

  validation {
    condition = alltrue([
      can(regex("^arn:aws:s3:::[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$", var.state_bucket_arn)),
      !strcontains(var.state_bucket_arn, "*"),
    ])
    error_message = "state_bucket_arn must be an S3 bucket ARN in the aws partition, with no wildcard."
  }
}

variable "state_access_log_bucket_arn" {
  type        = string
  description = "ARN of the state bucket's access-log bucket. CloudTrail records S3 data events for this bucket too. No wildcard."

  validation {
    condition = alltrue([
      can(regex("^arn:aws:s3:::[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$", var.state_access_log_bucket_arn)),
      !strcontains(var.state_access_log_bucket_arn, "*"),
    ])
    error_message = "state_access_log_bucket_arn must be an S3 bucket ARN in the aws partition, with no wildcard."
  }
}

variable "log_retention_days" {
  type        = number
  default     = 365
  description = "Days to keep CloudTrail log objects and the trail bucket's access logs. 365 matches the state access-log bucket. Raise it for a longer audit window."

  validation {
    condition = alltrue([
      var.log_retention_days >= 90,
      var.log_retention_days <= 2555,
    ])
    error_message = "log_retention_days must be from 90 through 2555."
  }
}

variable "create_organization_resources" {
  type        = bool
  default     = false
  description = "Create the organization trail, the GuardDuty organization configuration, and the organization analyzers. Leave false until detection/ has registered this account as delegated administrator. The bucket, key, and detector are created either way."
}

variable "enable_s3_protection" {
  type        = bool
  default     = true
  description = "Enable GuardDuty S3 protection. This watches S3 data events in every enrolled account. It is separate from the CloudTrail data events, which are limited to the two state buckets."
}

variable "enable_unused_access_analyzer" {
  type        = bool
  default     = false
  description = "Create an organization unused-access analyzer. Off by default. It is a per-role monthly charge across the organization. Requires create_organization_resources."
}

variable "unused_access_age_days" {
  type        = number
  default     = 90
  description = "Days before the unused-access analyzer reports an unused permission. Used only when that analyzer is enabled."

  validation {
    condition = alltrue([
      var.unused_access_age_days >= 1,
      var.unused_access_age_days <= 180,
    ])
    error_message = "unused_access_age_days must be from 1 through 180."
  }
}
