# Offline plan tests. The AWS provider is mocked. No account or email
# in this file is real.

mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "111111111111"
      arn        = "arn:aws:iam::111111111111:user/placeholder"
      id         = "111111111111"
      user_id    = "placeholder"
    }
  }
}

variables {
  aws_region              = "us-east-1"
  aws_account_id          = "111111111111"
  security_account_id     = "333333333333"
  name_prefix             = "example-foundation"
  billing_alarm_threshold = 10
  billing_alarm_email     = "billing-alerts@example.com"
}

run "billing_and_delegation" {
  command = plan

  assert {
    condition = alltrue([
      aws_cloudwatch_metric_alarm.estimated_charges.threshold == 10,
      aws_cloudwatch_metric_alarm.estimated_charges.namespace == "AWS/Billing",
      aws_cloudwatch_metric_alarm.estimated_charges.metric_name == "EstimatedCharges",
      aws_cloudwatch_metric_alarm.estimated_charges.comparison_operator == "GreaterThanThreshold",
      aws_cloudwatch_metric_alarm.estimated_charges.period == 21600,
      aws_cloudwatch_metric_alarm.estimated_charges.statistic == "Maximum",
      aws_cloudwatch_metric_alarm.estimated_charges.dimensions["Currency"] == "USD",
    ])
    error_message = "The alarm must watch AWS/Billing EstimatedCharges in USD against the configured threshold."
  }

  assert {
    condition = alltrue([
      aws_sns_topic.billing.kms_master_key_id == "arn:aws:kms:us-east-1:111111111111:alias/example-foundation-billing",
      aws_kms_key.billing.enable_key_rotation,
      aws_sns_topic_subscription.email.protocol == "email",
      strcontains(aws_sns_topic_policy.billing.policy, "aws:SourceArn"),
      strcontains(aws_kms_key.billing.policy, "cloudwatch.amazonaws.com"),
      strcontains(aws_kms_key.billing.policy, "aws:SourceArn"),
    ])
    error_message = "The topic must be encrypted with the billing key, and CloudWatch must be limited by SourceArn."
  }

  assert {
    condition = alltrue([
      aws_cloudtrail_organization_delegated_admin_account.security.account_id == "333333333333",
      aws_guardduty_organization_admin_account.security.admin_account_id == "333333333333",
      aws_organizations_delegated_administrator.access_analyzer.account_id == "333333333333",
      aws_organizations_delegated_administrator.access_analyzer.service_principal == "access-analyzer.amazonaws.com",
    ])
    error_message = "CloudTrail, GuardDuty, and Access Analyzer must delegate the Security account. This root must not recreate the organization."
  }
}

run "reject_non_billing_region" {
  command = plan

  variables {
    aws_region = "eu-west-1"
  }

  expect_failures = [
    var.aws_region,
  ]
}

run "reject_zero_threshold" {
  command = plan

  variables {
    billing_alarm_threshold = 0
  }

  expect_failures = [
    var.billing_alarm_threshold,
  ]
}

run "reject_management_as_delegated_admin" {
  command = plan

  variables {
    security_account_id = "111111111111"
  }

  expect_failures = [
    aws_cloudtrail_organization_delegated_admin_account.security,
  ]
}
