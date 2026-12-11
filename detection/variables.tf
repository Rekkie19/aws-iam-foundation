variable "aws_region" {
  type        = string
  description = "Region for this management-account provider. Must be us-east-1. The billing metric is published only there. Delegated administrator registration is global."

  validation {
    condition     = var.aws_region == "us-east-1"
    error_message = "Apply this root in us-east-1. AWS/Billing EstimatedCharges is published only in that region."
  }
}

variable "aws_account_id" {
  type        = string
  description = "Management account ID this root is applied in. A precondition checks it against the caller. Do not commit a real ID."
  sensitive   = true

  validation {
    condition     = can(regex("^[0-9]{12}$", var.aws_account_id))
    error_message = "aws_account_id must be exactly 12 digits."
  }
}

variable "security_account_id" {
  type        = string
  description = "Security account ID to register as delegated administrator. Do not commit a real ID."
  sensitive   = true

  validation {
    condition     = can(regex("^[0-9]{12}$", var.security_account_id))
    error_message = "security_account_id must be exactly 12 digits."
  }
}

variable "name_prefix" {
  type        = string
  description = "Prefix for the billing alarm, the SNS topic, and the KMS alias. Do not embed an account ID."

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{1,20}[a-z0-9]$", var.name_prefix))
    error_message = "name_prefix must be 3-22 characters: lowercase letters, digits, and hyphens, starting and ending with a letter or digit."
  }
}

variable "billing_alarm_threshold" {
  type        = number
  description = "Estimated monthly charges, in USD, that raise the billing alarm. The lockdown checklist starts near 10. Raise it when the real baseline is known."

  validation {
    condition = alltrue([
      var.billing_alarm_threshold > 0,
      var.billing_alarm_threshold <= 100000,
    ])
    error_message = "billing_alarm_threshold must be greater than 0 and at most 100000 USD."
  }
}

variable "billing_alarm_email" {
  type        = string
  description = "Email address that receives the billing alarm. AWS sends a confirmation that must be accepted. Do not commit a real address."
  sensitive   = true

  validation {
    condition = alltrue([
      can(regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", var.billing_alarm_email)),
      !strcontains(var.billing_alarm_email, "*"),
    ])
    error_message = "billing_alarm_email must be one email address, with no wildcard."
  }
}
