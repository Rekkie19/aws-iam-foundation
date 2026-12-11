resource "aws_guardduty_detector" "this" {
  enable                       = true
  finding_publishing_frequency = "SIX_HOURS"

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_guardduty_detector_feature" "this" {
  for_each = local.guardduty_features

  detector_id = aws_guardduty_detector.this.id
  name        = each.key
  status      = each.value
}

resource "aws_guardduty_organization_configuration" "this" {
  count = var.create_organization_resources ? 1 : 0

  detector_id                      = aws_guardduty_detector.this.id
  auto_enable_organization_members = "ALL"
}

resource "aws_guardduty_organization_configuration_feature" "this" {
  for_each = var.create_organization_resources ? local.guardduty_org_auto_enable : {}

  detector_id = aws_guardduty_detector.this.id
  name        = each.key
  auto_enable = each.value

  depends_on = [aws_guardduty_organization_configuration.this]
}
