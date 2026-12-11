resource "aws_accessanalyzer_analyzer" "external" {
  count = var.create_organization_resources ? 1 : 0

  analyzer_name = "${var.name_prefix}-external-access"
  type          = "ORGANIZATION"

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_accessanalyzer_analyzer" "unused" {
  count = var.create_organization_resources && var.enable_unused_access_analyzer ? 1 : 0

  analyzer_name = "${var.name_prefix}-unused-access"
  type          = "ORGANIZATION_UNUSED_ACCESS"

  configuration {
    unused_access {
      unused_access_age = var.unused_access_age_days
    }
  }
}
