output "billing_alarm_name" {
  description = "CloudWatch alarm that watches estimated charges."
  value       = aws_cloudwatch_metric_alarm.estimated_charges.alarm_name
}

output "billing_topic_arn" {
  description = "SNS topic for the billing alarm. Contains the account ID."
  value       = aws_sns_topic.billing.arn
  sensitive   = true
}

output "security_delegated_admin_account_id" {
  description = "Account registered as delegated administrator. This is an account ID."
  value       = aws_organizations_delegated_administrator.access_analyzer.account_id
  sensitive   = true
}
