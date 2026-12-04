data "aws_caller_identity" "current" {}

resource "aws_iam_role" "plan" {
  count = var.create_plan_role ? 1 : 0

  name                 = var.plan_role_name
  description          = var.plan_role_description
  assume_role_policy   = local.trust_policies.plan
  max_session_duration = 3600
  permissions_boundary = var.boundary_arn

  tags = {
    Role = var.plan_role_name
  }

  depends_on = [aws_iam_openid_connect_provider.github]

  lifecycle {
    precondition {
      condition     = data.aws_caller_identity.current.account_id == var.aws_account_id
      error_message = "aws_account_id must be the account this configuration is applied in."
    }

    precondition {
      condition     = length(var.plan_subjects) > 0
      error_message = "The plan role needs at least one subject."
    }

    precondition {
      condition     = alltrue([for subject in var.plan_subjects : !strcontains(subject, "*")])
      error_message = "Plan subjects must not contain a wildcard."
    }
  }
}

resource "aws_iam_role" "deploy" {
  name                 = var.deploy_role_name
  description          = var.deploy_role_description
  assume_role_policy   = local.trust_policies.deploy
  max_session_duration = 3600
  permissions_boundary = var.boundary_arn

  tags = {
    Role = var.deploy_role_name
  }

  depends_on = [aws_iam_openid_connect_provider.github]

  lifecycle {
    precondition {
      condition     = data.aws_caller_identity.current.account_id == var.aws_account_id
      error_message = "aws_account_id must be the account this configuration is applied in."
    }

    precondition {
      condition     = length(var.deploy_subjects) > 0
      error_message = "The deploy role needs at least one subject."
    }

    precondition {
      condition     = alltrue([for subject in var.deploy_subjects : !strcontains(subject, "*")])
      error_message = "Deploy subjects must not contain a wildcard."
    }

    precondition {
      condition = !var.prod_trust || alltrue([
        !var.create_plan_role,
        alltrue([
          for subject in var.deploy_subjects : alltrue([
            can(regex("^repo:[A-Za-z0-9][A-Za-z0-9-]{0,38}/[A-Za-z0-9_.-]{1,100}:environment:prod$", subject)),
            !strcontains(subject, "pull_request"),
            !strcontains(subject, ":ref:"),
          ])
        ]),
      ])
      error_message = "Prod trust is only repo:ORG/REPO:environment:prod. No plan role, no pull_request subject, and no ref subject."
    }
  }
}
