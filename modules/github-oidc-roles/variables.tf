variable "aws_region" {
  type        = string
  description = "Region for KMS ViaService conditions. IAM itself is global."
}

variable "aws_account_id" {
  type        = string
  description = "Account ID this module is applied in. A precondition checks it against the caller."
}

variable "thumbprint_list" {
  type        = list(string)
  default     = null
  description = "Optional OIDC thumbprints. Leave null. AWS does not validate them for GitHub Actions."
}

variable "create_plan_role" {
  type        = bool
  description = "Create the plan role. Dev sets true. Prod sets false. Prod has no pull_request role."
}

variable "prod_trust" {
  type        = bool
  description = "When true, deploy subjects must be exactly repo:ORG/REPO:environment:prod and the plan role must stay off."
}

variable "plan_role_name" {
  type        = string
  default     = "gha-dev-plan"
  description = "Plan role name. Used only when create_plan_role is true."
}

variable "deploy_role_name" {
  type        = string
  description = "Deploy role name. Dev uses gha-dev-deploy. Prod uses gha-prod-deploy."
}

variable "plan_role_description" {
  type        = string
  default     = "GitHub Actions plan role for the dev account. Trusts pull_request subjects only."
  description = "Plan role description. The default matches the dev role."
}

variable "deploy_role_description" {
  type        = string
  default     = "GitHub Actions apply role for the dev account. Trusts main and the dev environment, not pull requests."
  description = "Deploy role description. The default matches the dev role. Prod passes its own."
}

variable "plan_subjects" {
  type        = list(string)
  default     = []
  description = "Full sub claims for the plan role. Empty when create_plan_role is false."
}

variable "deploy_subjects" {
  type        = list(string)
  description = "Full sub claims for the deploy role. The caller builds them. This module rejects wildcards."
}

variable "boundary_arn" {
  type        = string
  description = "Permissions boundary ARN. Pass a constructed string so plan-time tests can read it. The caller depends_on the policy resource."
}

variable "state_bucket_name" {
  type        = string
  description = "Terraform state bucket the roles may use."
}

variable "state_key_prefix" {
  type        = string
  description = "Key prefix inside the state bucket, with a trailing slash."
}

variable "state_kms_key_arn" {
  type        = string
  description = "KMS key that encrypts the state bucket."
}

variable "deploy_actions" {
  type        = list(string)
  description = "Action allowlist for the deploy role. iam:PassRole is not in this list."
}

variable "deploy_resource_arns" {
  type        = list(string)
  description = "Resources for deploy_actions. The caller validates that the list is non-empty."
}

variable "pass_role_arns" {
  type        = list(string)
  default     = []
  description = "Role ARNs the deploy role may pass. Empty grants no iam:PassRole. No wildcards."
}
