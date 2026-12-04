locals {
  # Commercial partition. Region validation already rejects GovCloud names.
  boundary_arn = "arn:aws:iam::${var.aws_account_id}:policy/${var.boundary_policy_name}"

  plan_subs = sort([
    for suffix in var.plan_subjects :
    "repo:${var.github_org}/${var.github_repo}:${suffix}"
  ])

  deploy_subs = sort(concat(
    [for ref in var.deploy_refs : "repo:${var.github_org}/${var.github_repo}:ref:${ref}"],
    [for environment in var.deploy_environments : "repo:${var.github_org}/${var.github_repo}:environment:${environment}"],
  ))
}
