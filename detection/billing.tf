resource "aws_kms_key" "billing" {
  description             = "Encrypts the billing-alarm SNS topic for ${var.name_prefix}."
  deletion_window_in_days = 30
  enable_key_rotation     = true
  rotation_period_in_days = 365
  policy                  = local.billing_key_policy

  #checkov:skip=CKV_AWS_356:KMS key policies require Resource "*". CloudWatch and SNS are limited by SourceArn to this alarm and this topic.
  #checkov:skip=CKV_AWS_111:Key administration is an unconstrained action by design and still needs an identity policy. Cryptographic actions are condition-scoped.
  #checkov:skip=CKV_AWS_109:PutKeyPolicy and CreateGrant cannot name a key ARN inside a key policy. Identity policies remain the second gate.

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_kms_alias" "billing" {
  name          = local.billing_key_alias
  target_key_id = aws_kms_key.billing.key_id
}

resource "aws_sns_topic" "billing" {
  name              = local.topic_name
  kms_master_key_id = local.billing_key_alias_arn

  depends_on = [aws_kms_alias.billing]
}

resource "aws_sns_topic_policy" "billing" {
  #checkov:skip=CKV_AWS_385:The only AWS principal is this account's root. CloudWatch may publish only when SourceArn is this alarm and SourceAccount is this account.
  arn    = aws_sns_topic.billing.arn
  policy = local.topic_policy
}

resource "aws_sns_topic_subscription" "email" {
  topic_arn = aws_sns_topic.billing.arn
  protocol  = "email"
  endpoint  = var.billing_alarm_email
}

resource "aws_cloudwatch_metric_alarm" "estimated_charges" {
  alarm_name          = local.alarm_name
  alarm_description   = "Estimated charges for this payer account exceeded the configured USD threshold."
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  metric_name         = "EstimatedCharges"
  namespace           = "AWS/Billing"
  period              = 21600
  statistic           = "Maximum"
  threshold           = var.billing_alarm_threshold
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.billing.arn]

  dimensions = {
    Currency = "USD"
  }
}
