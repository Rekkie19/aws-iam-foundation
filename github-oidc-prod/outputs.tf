output "oidc_provider_arn" {
  description = "GitHub OIDC provider ARN in the prod account. Contains the account ID."
  value       = module.roles.oidc_provider_arn
  sensitive   = true
}

output "deploy_role_arn" {
  description = "ARN to store in the GitHub environment variable AWS_PROD_DEPLOY_ROLE_ARN. Contains the account ID."
  value       = module.roles.deploy_role_arn
  sensitive   = true
}

output "boundary_policy_name" {
  description = "Permissions boundary attached to gha-prod-deploy."
  value       = module.boundary.policy_name
}

output "role_checks" {
  description = "Plan-time role attributes for the offline tests. Contains the account ID."
  value       = module.roles.role_checks
  sensitive   = true
}

output "boundary_policy" {
  description = "GhaProdBoundary document. Uses an account wildcard, not an account ID."
  value       = module.boundary.policy_document
}

output "deploy_subjects" {
  description = "Exact sub claims gha-prod-deploy accepts."
  value       = local.deploy_subs
}
