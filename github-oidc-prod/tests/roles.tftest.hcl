# Offline plan tests. The AWS provider is mocked. No account, org, or
# repository in this file is real.

mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "444444444444"
      arn        = "arn:aws:iam::444444444444:user/placeholder"
      id         = "444444444444"
      user_id    = "placeholder"
    }
  }
}

variables {
  aws_region        = "us-east-1"
  aws_account_id    = "444444444444"
  github_org        = "example-org"
  github_repo       = "example-repo"
  state_bucket_name = "name-prefix-tfstate"
  state_key_prefix  = "envs/prod/"
  state_kms_key_arn = "arn:aws:kms:us-east-1:111111111111:key/00000000-0000-0000-0000-000000000000"
  deploy_resource_arns = [
    "arn:aws:s3:::example-prod-placeholder",
  ]
}

run "prod_role" {
  command = plan

  assert {
    condition     = output.role_checks.plan_role_count == 0
    error_message = "Prod has no plan role and no pull_request trust."
  }

  assert {
    condition     = output.role_checks.deploy_name == "gha-prod-deploy"
    error_message = "The prod deploy role must be named gha-prod-deploy."
  }

  assert {
    condition     = toset(keys(jsondecode(output.role_checks.deploy_assume_role_policy).Statement[0].Condition)) == toset(["StringEquals"])
    error_message = "The trust policy must use StringEquals and must not use StringLike."
  }

  assert {
    condition     = jsondecode(output.role_checks.deploy_assume_role_policy).Statement[0].Condition.StringEquals["token.actions.githubusercontent.com:aud"] == "sts.amazonaws.com"
    error_message = "The role must require audience sts.amazonaws.com."
  }

  assert {
    condition = jsondecode(output.role_checks.deploy_assume_role_policy).Statement[0].Condition.StringEquals["token.actions.githubusercontent.com:sub"] == [
      "repo:example-org/example-repo:environment:prod",
    ]
    error_message = "gha-prod-deploy must trust only the environment:prod subject for the configured repository."
  }

  assert {
    condition     = output.role_checks.deploy_max_session_duration == 3600
    error_message = "The session must be limited to 3600 seconds."
  }

  assert {
    condition     = output.role_checks.deploy_permissions_boundary == "arn:aws:iam::444444444444:policy/GhaProdBoundary"
    error_message = "The role must wear the GhaProdBoundary permissions boundary."
  }

  assert {
    condition = (
      length(output.role_checks.managed_policy_arns) == 0
      && !strcontains(output.role_checks.deploy_actions_policy, "AdministratorAccess")
      && !strcontains(output.role_checks.deploy_actions_policy, "iam:PassRole")
    )
    error_message = "Prod attaches no managed policy. The identity policy has no AdministratorAccess and no iam:PassRole."
  }

  assert {
    condition = alltrue([
      strcontains(output.boundary_policy, "DenyKmsKeyDestruction"),
      strcontains(output.boundary_policy, "kms:ScheduleKeyDeletion"),
      strcontains(output.boundary_policy, "kms:DisableKey"),
      strcontains(output.boundary_policy, "DenyCloudTrailTrailStop"),
      strcontains(output.boundary_policy, "cloudtrail:DeleteTrail"),
      strcontains(output.boundary_policy, "cloudtrail:StopLogging"),
      strcontains(output.boundary_policy, "DenyStateObjectVersionDeletion"),
      strcontains(output.boundary_policy, "s3:DeleteObjectVersion"),
      strcontains(output.boundary_policy, "policy/GhaProdBoundary"),
    ])
    error_message = "GhaProdBoundary must keep the dev denies and add the KMS, CloudTrail, and object-version denies."
  }
}

run "reject_pull_request_subject" {
  command = plan

  variables {
    trust_subject_suffix = "pull_request"
  }

  expect_failures = [
    var.trust_subject_suffix,
  ]
}

run "reject_ref_subject" {
  command = plan

  variables {
    trust_subject_suffix = "ref:refs/heads/main"
  }

  expect_failures = [
    var.trust_subject_suffix,
  ]
}

run "reject_wildcard_subject" {
  command = plan

  variables {
    trust_subject_suffix = "environment:*"
  }

  expect_failures = [
    var.trust_subject_suffix,
  ]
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

run "reject_empty_deploy_resource_arns" {
  command = plan

  variables {
    deploy_resource_arns = []
  }

  expect_failures = [
    var.deploy_resource_arns,
  ]
}
