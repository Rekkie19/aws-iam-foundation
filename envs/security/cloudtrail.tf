resource "aws_cloudtrail" "organization" {
  #checkov:skip=CKV2_AWS_10:The organization trail is stored in S3. Shipping every management event in every account to CloudWatch Logs is a standing ingestion charge this foundation does not take.
  count = var.create_organization_resources ? 1 : 0

  name                          = local.trail_name
  s3_bucket_name                = aws_s3_bucket.trail.id
  kms_key_id                    = local.trail_key_alias_arn
  is_organization_trail         = true
  is_multi_region_trail         = true
  include_global_service_events = true
  enable_log_file_validation    = true
  enable_logging                = true

  advanced_event_selector {
    name = "Management events"

    field_selector {
      field  = "eventCategory"
      equals = ["Management"]
    }
  }

  advanced_event_selector {
    name = "Terraform state bucket data events"

    field_selector {
      field  = "eventCategory"
      equals = ["Data"]
    }

    field_selector {
      field  = "resources.type"
      equals = ["AWS::S3::Object"]
    }

    field_selector {
      field       = "resources.ARN"
      starts_with = local.data_event_prefixes
    }
  }

  depends_on = [
    aws_s3_bucket_policy.trail,
    aws_kms_alias.trail,
  ]

  lifecycle {
    prevent_destroy = true
  }
}
