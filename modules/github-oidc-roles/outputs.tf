output "oidc_provider_arn" {
  description = "GitHub OIDC provider ARN. Contains the account ID."
  value       = aws_iam_openid_connect_provider.github.arn
  sensitive   = true
}

output "plan_role_arn" {
  description = "Plan role ARN, or null when the plan role is not created. Contains the account ID."
  value       = var.create_plan_role ? aws_iam_role.plan[0].arn : null
  sensitive   = true
}

output "deploy_role_arn" {
  description = "Deploy role ARN. Contains the account ID."
  value       = aws_iam_role.deploy.arn
  sensitive   = true
}

output "deploy_role_name" {
  description = "Deploy role name."
  value       = aws_iam_role.deploy.name
}

# terraform test can read outputs. It cannot read resources inside this module.
# These values are known at plan. The trust policy contains the account ID.
output "role_checks" {
  description = "Plan-time role attributes for the offline tests."
  value = {
    oidc_url                    = aws_iam_openid_connect_provider.github.url
    oidc_client_ids             = aws_iam_openid_connect_provider.github.client_id_list
    plan_role_count             = length(aws_iam_role.plan)
    plan_assume_role_policy     = try(aws_iam_role.plan[0].assume_role_policy, null)
    deploy_name                 = aws_iam_role.deploy.name
    deploy_assume_role_policy   = aws_iam_role.deploy.assume_role_policy
    plan_max_session_duration   = try(aws_iam_role.plan[0].max_session_duration, null)
    deploy_max_session_duration = aws_iam_role.deploy.max_session_duration
    plan_permissions_boundary   = try(aws_iam_role.plan[0].permissions_boundary, null)
    deploy_permissions_boundary = aws_iam_role.deploy.permissions_boundary
    managed_policy_arns         = [for attachment in aws_iam_role_policy_attachment.managed : attachment.policy_arn]
    deploy_actions_policy       = aws_iam_role_policy.deploy_actions.policy
    plan_state_policy           = try(aws_iam_role_policy.plan_state[0].policy, null)
  }
  sensitive = true
}
