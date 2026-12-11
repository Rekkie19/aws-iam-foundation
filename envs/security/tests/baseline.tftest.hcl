# Offline plan tests. The AWS provider is mocked. No account or organization
# in this file is real.

mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "333333333333"
      arn        = "arn:aws:iam::333333333333:user/placeholder"
      id         = "333333333333"
      user_id    = "placeholder"
    }
  }
}

variables {
  aws_region                    = "us-east-1"
  aws_account_id                = "333333333333"
  management_account_id         = "111111111111"
  organization_id               = "o-exampleorg1"
  name_prefix                   = "example-foundation"
  state_bucket_arn              = "arn:aws:s3:::example-foundation-tfstate"
  state_access_log_bucket_arn   = "arn:aws:s3:::example-foundation-tfstate-logs"
  create_organization_resources = true
}

run "organization_trail" {
  command = plan

  assert {
    condition = alltrue([
      aws_s3_bucket_public_access_block.trail.block_public_acls,
      aws_s3_bucket_public_access_block.trail.block_public_policy,
      aws_s3_bucket_public_access_block.trail.ignore_public_acls,
      aws_s3_bucket_public_access_block.trail.restrict_public_buckets,
      aws_s3_bucket_public_access_block.access_logs.block_public_acls,
      aws_s3_bucket_public_access_block.access_logs.restrict_public_buckets,
    ])
    error_message = "The trail bucket and its access-log bucket must block public access."
  }

  assert {
    condition = alltrue([
      alltrue([
        for rule in aws_s3_bucket_server_side_encryption_configuration.trail.rule :
        alltrue([
          for algorithm in rule.apply_server_side_encryption_by_default :
          algorithm.sse_algorithm == "aws:kms"
        ])
      ]),
      aws_kms_key.trail.enable_key_rotation,
      alltrue([
        for rule in aws_s3_bucket_server_side_encryption_configuration.access_logs.rule :
        alltrue([
          for algorithm in rule.apply_server_side_encryption_by_default :
          algorithm.sse_algorithm == "AES256"
        ])
      ]),
    ])
    error_message = "The trail bucket must use a rotating customer-managed key. Access logs stay on SSE-S3."
  }

  assert {
    condition = alltrue([
      aws_cloudtrail.organization[0].is_organization_trail,
      aws_cloudtrail.organization[0].is_multi_region_trail,
      aws_cloudtrail.organization[0].include_global_service_events,
      aws_cloudtrail.organization[0].enable_log_file_validation,
      aws_cloudtrail.organization[0].enable_logging,
      aws_cloudtrail.organization[0].kms_key_id == "arn:aws:kms:us-east-1:333333333333:alias/example-foundation-cloudtrail",
    ])
    error_message = "The organization trail must be multi-region, include global events, validate log files, and use the trail key."
  }

  assert {
    condition = alltrue([
      strcontains(jsonencode(aws_cloudtrail.organization[0].advanced_event_selector), "Management"),
      strcontains(jsonencode(aws_cloudtrail.organization[0].advanced_event_selector), "arn:aws:s3:::example-foundation-tfstate/"),
      strcontains(jsonencode(aws_cloudtrail.organization[0].advanced_event_selector), "arn:aws:s3:::example-foundation-tfstate-logs/"),
      strcontains(aws_s3_bucket_policy.trail.policy, "aws:SecureTransport"),
      strcontains(aws_s3_bucket_policy.trail.policy, "aws:SourceArn"),
      strcontains(aws_kms_key.trail.policy, "aws:SourceArn"),
    ])
    error_message = "The trail must record management events and data events for both state buckets. Bucket and key policies must name SourceArn and require TLS."
  }

  assert {
    condition = (
      aws_guardduty_organization_configuration.this[0].auto_enable_organization_members == "ALL"
      && aws_guardduty_detector_feature.this["S3_DATA_EVENTS"].status == "ENABLED"
      && aws_guardduty_detector_feature.this["RUNTIME_MONITORING"].status == "DISABLED"
      && aws_guardduty_detector_feature.this["EKS_AUDIT_LOGS"].status == "DISABLED"
      && aws_accessanalyzer_analyzer.external[0].type == "ORGANIZATION"
      && length(aws_accessanalyzer_analyzer.unused) == 0
    )
    error_message = "GuardDuty must auto-enable members, enable only S3 protection, and the external-access analyzer must be an organization analyzer. Unused access stays off."
  }
}

run "before_delegation" {
  command = plan

  variables {
    create_organization_resources = false
  }

  assert {
    condition = alltrue([
      length(aws_cloudtrail.organization) == 0,
      length(aws_guardduty_organization_configuration.this) == 0,
      length(aws_accessanalyzer_analyzer.external) == 0,
      aws_guardduty_detector.this.enable,
      aws_s3_bucket_public_access_block.trail.block_public_policy,
    ])
    error_message = "Before delegation, the bucket and detector exist and the organization trail does not."
  }
}

run "reject_wildcard_bucket" {
  command = plan

  variables {
    state_bucket_arn = "arn:aws:s3:::example-*"
  }

  expect_failures = [
    var.state_bucket_arn,
  ]
}

run "reject_same_state_buckets" {
  command = plan

  variables {
    state_access_log_bucket_arn = "arn:aws:s3:::example-foundation-tfstate"
  }

  expect_failures = [
    aws_kms_key.trail,
  ]
}
