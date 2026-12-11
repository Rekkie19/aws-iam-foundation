locals {
  # Commercial partition. Region validation already rejects GovCloud names.
  boundary_arn = "arn:aws:iam::${var.aws_account_id}:policy/${var.boundary_policy_name}"

  # One subject. The suffix is pinned to environment:prod by validation.
  deploy_subs = [
    "repo:${var.github_org}/${var.github_repo}:${var.trust_subject_suffix}",
  ]
}
