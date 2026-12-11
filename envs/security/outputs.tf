output "trail_bucket_name" {
  description = "Organization CloudTrail log bucket. The name does not contain an account ID."
  value       = aws_s3_bucket.trail.id
}

output "trail_key_alias_arn" {
  description = "KMS alias used by the organization trail. Contains the account ID."
  value       = local.trail_key_alias_arn
  sensitive   = true
}

output "trail_arn" {
  description = "Organization trail ARN when the trail exists. Contains the account ID. Null until create_organization_resources is true."
  value       = one(aws_cloudtrail.organization[*].arn)
  sensitive   = true
}

output "guardduty_detector_id" {
  description = "GuardDuty detector in the Security account."
  value       = aws_guardduty_detector.this.id
}

output "external_access_analyzer_name" {
  description = "Organization external-access analyzer name. Null until create_organization_resources is true."
  value       = one(aws_accessanalyzer_analyzer.external[*].analyzer_name)
}
