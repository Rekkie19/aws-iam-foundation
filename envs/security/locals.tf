locals {
  # Commercial partition. Region validation already rejects GovCloud names.
  trail_name             = "${var.name_prefix}-org"
  trail_bucket_name      = "${var.name_prefix}-cloudtrail"
  access_log_bucket_name = "${var.name_prefix}-cloudtrail-logs"
  trail_bucket_arn       = "arn:aws:s3:::${local.trail_bucket_name}"
  access_log_bucket_arn  = "arn:aws:s3:::${local.access_log_bucket_name}"
  access_log_prefix      = "cloudtrail/"

  trail_arn = "arn:aws:cloudtrail:${var.aws_region}:${var.aws_account_id}:trail/${local.trail_name}"

  # Alias ARN is known at plan. The key id is not.
  trail_key_alias     = "alias/${var.name_prefix}-cloudtrail"
  trail_key_alias_arn = "arn:aws:kms:${var.aws_region}:${var.aws_account_id}:alias/${var.name_prefix}-cloudtrail"

  kms_via_s3 = "s3.${var.aws_region}.amazonaws.com"

  # Organization trails write under the org id. The account prefixes cover the
  # management account and this account if delivery also uses those paths.
  log_prefixes = [
    "AWSLogs/${var.organization_id}/*",
    "AWSLogs/${var.management_account_id}/*",
    "AWSLogs/${var.aws_account_id}/*",
  ]

  data_event_prefixes = [
    "${var.state_bucket_arn}/",
    "${var.state_access_log_bucket_arn}/",
  ]

  guardduty_features = {
    S3_DATA_EVENTS         = var.enable_s3_protection ? "ENABLED" : "DISABLED"
    EKS_AUDIT_LOGS         = "DISABLED"
    EBS_MALWARE_PROTECTION = "DISABLED"
    RDS_LOGIN_EVENTS       = "DISABLED"
    LAMBDA_NETWORK_LOGS    = "DISABLED"
    RUNTIME_MONITORING     = "DISABLED"
  }

  guardduty_org_auto_enable = {
    for name, status in local.guardduty_features :
    name => status == "ENABLED" ? "ALL" : "NONE"
  }
}

locals {
  trail_bucket_policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat(
      [
        {
          Sid       = "DenyInsecureTransport"
          Effect    = "Deny"
          Principal = "*"
          Action    = "s3:*"
          Resource = [
            local.trail_bucket_arn,
            "${local.trail_bucket_arn}/*",
          ]
          Condition = {
            Bool = {
              "aws:SecureTransport" = "false"
            }
          }
        },
        {
          Sid       = "DenyUnencryptedOrNonKmsUploads"
          Effect    = "Deny"
          Principal = "*"
          Action    = "s3:PutObject"
          Resource  = "${local.trail_bucket_arn}/*"
          Condition = {
            StringNotEqualsIfExists = {
              "s3:x-amz-server-side-encryption" = "aws:kms"
            }
          }
        },
        {
          Sid       = "AllowCloudTrailBucketRead"
          Effect    = "Allow"
          Principal = { Service = "cloudtrail.amazonaws.com" }
          Action    = ["s3:GetBucketAcl", "s3:GetBucketLocation"]
          Resource  = local.trail_bucket_arn
          Condition = {
            StringEquals = {
              "aws:SourceArn"     = local.trail_arn
              "aws:SourceAccount" = var.aws_account_id
            }
          }
        },
        {
          Sid       = "AllowCloudTrailWriteOrgPrefix"
          Effect    = "Allow"
          Principal = { Service = "cloudtrail.amazonaws.com" }
          Action    = "s3:PutObject"
          Resource  = "${local.trail_bucket_arn}/${local.log_prefixes[0]}"
          Condition = {
            StringEquals = {
              "aws:SourceArn"     = local.trail_arn
              "aws:SourceAccount" = var.aws_account_id
            }
          }
        },
        {
          Sid       = "AllowCloudTrailWriteManagementPrefix"
          Effect    = "Allow"
          Principal = { Service = "cloudtrail.amazonaws.com" }
          Action    = "s3:PutObject"
          Resource  = "${local.trail_bucket_arn}/${local.log_prefixes[1]}"
          Condition = {
            StringEquals = {
              "aws:SourceArn"     = local.trail_arn
              "aws:SourceAccount" = var.aws_account_id
            }
          }
        },
        {
          Sid       = "AllowCloudTrailWriteSecurityPrefix"
          Effect    = "Allow"
          Principal = { Service = "cloudtrail.amazonaws.com" }
          Action    = "s3:PutObject"
          Resource  = "${local.trail_bucket_arn}/${local.log_prefixes[2]}"
          Condition = {
            StringEquals = {
              "aws:SourceArn"     = local.trail_arn
              "aws:SourceAccount" = var.aws_account_id
            }
          }
        },
      ],
    )
  })

  access_log_bucket_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AllowS3LogDelivery"
        Effect    = "Allow"
        Principal = { Service = "logging.s3.amazonaws.com" }
        Action    = "s3:PutObject"
        Resource  = "${local.access_log_bucket_arn}/${local.access_log_prefix}*"
        Condition = {
          ArnLike = {
            "aws:SourceArn" = local.trail_bucket_arn
          }
          StringEquals = {
            "aws:SourceAccount" = var.aws_account_id
          }
        }
      },
      {
        Sid       = "DenyInsecureTransport"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource = [
          local.access_log_bucket_arn,
          "${local.access_log_bucket_arn}/*",
        ]
        Condition = {
          Bool = {
            "aws:SecureTransport" = "false"
          }
        }
      },
      {
        Sid       = "DenyWrongEncryptionHeader"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:PutObject"
        Resource  = "${local.access_log_bucket_arn}/*"
        Condition = {
          StringNotEqualsIfExists = {
            "s3:x-amz-server-side-encryption" = "AES256"
          }
        }
      },
    ]
  })

  # KMS key policies accept only Resource "*". Administration is delegated to
  # IAM in this account. CloudTrail encrypts with the trail ARN as context.
  # Readers decrypt through S3 for this bucket.
  trail_key_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AccountAdministersKey"
        Effect    = "Allow"
        Principal = { AWS = "arn:aws:iam::${var.aws_account_id}:root" }
        Action = [
          "kms:CancelKeyDeletion",
          "kms:CreateGrant",
          "kms:DescribeKey",
          "kms:DisableKey",
          "kms:DisableKeyRotation",
          "kms:EnableKey",
          "kms:EnableKeyRotation",
          "kms:GetKeyPolicy",
          "kms:GetKeyRotationStatus",
          "kms:ListGrants",
          "kms:ListKeyPolicies",
          "kms:ListResourceTags",
          "kms:PutKeyPolicy",
          "kms:RevokeGrant",
          "kms:RotateKeyOnDemand",
          "kms:ScheduleKeyDeletion",
          "kms:TagResource",
          "kms:UntagResource",
          "kms:UpdateKeyDescription",
        ]
        Resource = "*"
      },
      {
        Sid       = "AllowCloudTrailEncrypt"
        Effect    = "Allow"
        Principal = { Service = "cloudtrail.amazonaws.com" }
        Action = [
          "kms:DescribeKey",
          "kms:GenerateDataKey*",
        ]
        Resource = "*"
        Condition = {
          StringEquals = {
            "aws:SourceArn"                            = local.trail_arn
            "aws:SourceAccount"                        = var.aws_account_id
            "kms:EncryptionContext:aws:cloudtrail:arn" = local.trail_arn
          }
        }
      },
      {
        Sid       = "ReadLogsThroughS3"
        Effect    = "Allow"
        Principal = { AWS = "arn:aws:iam::${var.aws_account_id}:root" }
        Action = [
          "kms:Decrypt",
          "kms:DescribeKey",
        ]
        Resource = "*"
        Condition = {
          StringEquals = {
            "kms:CallerAccount" = var.aws_account_id
            "kms:ViaService"    = local.kms_via_s3
          }
          ArnLikeIfExists = {
            "kms:EncryptionContext:aws:s3:arn" = [
              local.trail_bucket_arn,
              "${local.trail_bucket_arn}/*",
            ]
          }
        }
      },
    ]
  })
}
