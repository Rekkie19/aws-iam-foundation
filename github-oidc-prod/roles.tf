module "boundary" {
  source = "./modules/gha-prod-boundary"

  policy_name = var.boundary_policy_name
}

module "roles" {
  source = "../modules/github-oidc-roles"

  aws_region              = var.aws_region
  aws_account_id          = var.aws_account_id
  thumbprint_list         = var.thumbprint_list
  create_plan_role        = false
  prod_trust              = true
  deploy_role_name        = "gha-prod-deploy"
  deploy_role_description = "GitHub Actions apply role for the prod account. Trusts only the prod environment subject."
  deploy_subjects         = local.deploy_subs
  boundary_arn            = local.boundary_arn
  state_bucket_name       = var.state_bucket_name
  state_key_prefix        = var.state_key_prefix
  state_kms_key_arn       = var.state_kms_key_arn
  deploy_actions          = var.deploy_actions
  deploy_resource_arns    = var.deploy_resource_arns
  pass_role_arns          = var.pass_role_arns

  depends_on = [module.boundary]
}
