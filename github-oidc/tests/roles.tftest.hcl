# Offline plan tests. The AWS provider is mocked. No account, org, or
# repository in this file is real.

mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "222222222222"
      arn        = "arn:aws:iam::222222222222:user/placeholder"
      id         = "222222222222"
      user_id    = "placeholder"
    }
  }
}

variables {
  aws_region           = "us-east-1"
  aws_account_id       = "222222222222"
  github_org           = "example-org"
  github_repo          = "example-repo"
  state_bucket_name    = "name-prefix-tfstate"
  state_key_prefix     = "envs/dev/"
  state_kms_key_arn    = "arn:aws:kms:us-east-1:111111111111:key/00000000-0000-0000-0000-000000000000"
  deploy_resource_arns = ["*"]
}

run "roles" {
  command = plan

  assert {
    condition = (
      output.role_checks.oidc_url == "https://token.actions.githubusercontent.com"
      && toset(output.role_checks.oidc_client_ids) == toset(["sts.amazonaws.com"])
    )
    error_message = "The OIDC provider must be the GitHub Actions issuer with audience sts.amazonaws.com."
  }

  assert {
    condition = (
      toset(keys(jsondecode(output.role_checks.plan_assume_role_policy).Statement[0].Condition)) == toset(["StringEquals"])
      && toset(keys(jsondecode(output.role_checks.deploy_assume_role_policy).Statement[0].Condition)) == toset(["StringEquals"])
    )
    error_message = "Trust policies must use StringEquals and must not use StringLike."
  }

  assert {
    condition = (
      jsondecode(output.role_checks.plan_assume_role_policy).Statement[0].Condition.StringEquals["token.actions.githubusercontent.com:aud"] == "sts.amazonaws.com"
      && jsondecode(output.role_checks.deploy_assume_role_policy).Statement[0].Condition.StringEquals["token.actions.githubusercontent.com:aud"] == "sts.amazonaws.com"
    )
    error_message = "Both roles must require audience sts.amazonaws.com."
  }

  assert {
    condition = toset(jsondecode(output.role_checks.plan_assume_role_policy).Statement[0].Condition.StringEquals["token.actions.githubusercontent.com:sub"]) == toset([
      "repo:example-org/example-repo:pull_request",
    ])
    error_message = "gha-dev-plan must trust only the pull_request subject for the configured repository."
  }

  assert {
    condition = toset(jsondecode(output.role_checks.deploy_assume_role_policy).Statement[0].Condition.StringEquals["token.actions.githubusercontent.com:sub"]) == toset([
      "repo:example-org/example-repo:ref:refs/heads/main",
      "repo:example-org/example-repo:environment:dev",
    ])
    error_message = "gha-dev-deploy must trust only refs/heads/main and environment dev."
  }

  assert {
    condition = (
      output.role_checks.plan_max_session_duration == 3600
      && output.role_checks.deploy_max_session_duration == 3600
    )
    error_message = "Both roles must limit the session to 3600 seconds."
  }

  assert {
    condition = (
      output.role_checks.plan_permissions_boundary == "arn:aws:iam::222222222222:policy/GhaDevBoundary"
      && output.role_checks.deploy_permissions_boundary == "arn:aws:iam::222222222222:policy/GhaDevBoundary"
    )
    error_message = "Both roles must wear the GhaDevBoundary permissions boundary."
  }

  assert {
    condition = (
      output.role_checks.plan_role_count == 1
      && output.role_checks.managed_policy_arns == ["arn:aws:iam::aws:policy/ReadOnlyAccess"]
      && alltrue([
        for policy_arn in output.role_checks.managed_policy_arns :
        !strcontains(policy_arn, "AdministratorAccess")
      ])
      && !strcontains(output.role_checks.deploy_actions_policy, "AdministratorAccess")
      && !strcontains(output.role_checks.deploy_actions_policy, "iam:PassRole")
    )
    error_message = "The only managed policy is ReadOnlyAccess on the plan role. Deploy has no AdministratorAccess and no iam:PassRole."
  }

  assert {
    condition = (
      strcontains(output.role_checks.plan_state_policy, "*.tflock")
      && strcontains(output.role_checks.plan_state_policy, "s3:PutObject")
      && strcontains(output.role_checks.plan_state_policy, "s3:DeleteObject")
    )
    error_message = "The plan role must be able to write the lock object under the state prefix."
  }
}

run "reject_wildcard_org" {
  command = plan

  variables {
    github_org = "example-*"
  }

  expect_failures = [
    var.github_org,
  ]
}

run "reject_wildcard_repo" {
  command = plan

  variables {
    github_repo = "*"
  }

  expect_failures = [
    var.github_repo,
  ]
}

run "reject_empty_org" {
  command = plan

  variables {
    github_org = ""
  }

  expect_failures = [
    var.github_org,
  ]
}

run "reject_wildcard_ref" {
  command = plan

  variables {
    deploy_refs = ["refs/heads/*"]
  }

  expect_failures = [
    var.deploy_refs,
  ]
}
