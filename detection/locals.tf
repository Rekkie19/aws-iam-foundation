locals {
  alarm_name = "${var.name_prefix}-estimated-charges"
  topic_name = "${var.name_prefix}-billing-alarm"

  billing_key_alias     = "alias/${var.name_prefix}-billing"
  billing_key_alias_arn = "arn:aws:kms:us-east-1:${var.aws_account_id}:alias/${var.name_prefix}-billing"
  alarm_arn             = "arn:aws:cloudwatch:us-east-1:${var.aws_account_id}:alarm:${local.alarm_name}"
  topic_arn             = "arn:aws:sns:us-east-1:${var.aws_account_id}:${local.topic_name}"
}

locals {
  topic_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AccountManagesTopic"
        Effect    = "Allow"
        Principal = { AWS = "arn:aws:iam::${var.aws_account_id}:root" }
        Action = [
          "sns:AddPermission",
          "sns:DeleteTopic",
          "sns:GetTopicAttributes",
          "sns:ListSubscriptionsByTopic",
          "sns:Publish",
          "sns:Receive",
          "sns:RemovePermission",
          "sns:SetTopicAttributes",
          "sns:Subscribe",
        ]
        Resource = local.topic_arn
      },
      {
        Sid       = "AllowCloudWatchPublish"
        Effect    = "Allow"
        Principal = { Service = "cloudwatch.amazonaws.com" }
        Action    = "sns:Publish"
        Resource  = local.topic_arn
        Condition = {
          StringEquals = {
            "aws:SourceArn"     = local.alarm_arn
            "aws:SourceAccount" = var.aws_account_id
          }
        }
      },
    ]
  })

  billing_key_policy = jsonencode({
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
        Sid       = "AllowCloudWatchForThisAlarm"
        Effect    = "Allow"
        Principal = { Service = "cloudwatch.amazonaws.com" }
        Action = [
          "kms:Decrypt",
          "kms:GenerateDataKey*",
        ]
        Resource = "*"
        Condition = {
          StringEquals = {
            "aws:SourceArn"     = local.alarm_arn
            "aws:SourceAccount" = var.aws_account_id
          }
        }
      },
      {
        Sid       = "AllowSnsForThisTopic"
        Effect    = "Allow"
        Principal = { Service = "sns.amazonaws.com" }
        Action = [
          "kms:Decrypt",
          "kms:GenerateDataKey*",
        ]
        Resource = "*"
        Condition = {
          StringEquals = {
            "aws:SourceArn"     = local.topic_arn
            "aws:SourceAccount" = var.aws_account_id
          }
        }
      },
    ]
  })
}
