resource "aws_kms_key" "trail" {
  description             = "Encrypts the organization CloudTrail log bucket for ${var.name_prefix}."
  deletion_window_in_days = 30
  enable_key_rotation     = true
  rotation_period_in_days = 365
  policy                  = local.trail_key_policy

  #checkov:skip=CKV_AWS_356:KMS key policies require Resource "*". CloudTrail encrypt is limited by SourceArn and the trail encryption context. Reads go through S3 for this bucket.
  #checkov:skip=CKV_AWS_111:Key administration is an unconstrained action by design and still needs an identity policy. Cryptographic actions are condition-scoped.
  #checkov:skip=CKV_AWS_109:PutKeyPolicy and CreateGrant cannot name a key ARN inside a key policy. Identity policies remain the second gate.

  lifecycle {
    prevent_destroy = true

    precondition {
      condition     = data.aws_caller_identity.current.account_id == var.aws_account_id
      error_message = "aws_account_id must be the Security account this root is applied in."
    }

    precondition {
      condition     = var.state_bucket_arn != var.state_access_log_bucket_arn
      error_message = "The state bucket and its access-log bucket must be different."
    }

    precondition {
      condition = alltrue([
        var.state_bucket_arn != local.trail_bucket_arn,
        var.state_access_log_bucket_arn != local.trail_bucket_arn,
        var.state_bucket_arn != local.access_log_bucket_arn,
        var.state_access_log_bucket_arn != local.access_log_bucket_arn,
      ])
      error_message = "CloudTrail data events must name the Terraform state buckets, not this trail's own buckets."
    }
  }
}

resource "aws_kms_alias" "trail" {
  name          = local.trail_key_alias
  target_key_id = aws_kms_key.trail.key_id
}

data "aws_caller_identity" "current" {}
