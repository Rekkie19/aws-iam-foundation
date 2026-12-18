# Trusted access for these services is already set on aws_organizations_organization
# in the organization root. These resources only register the delegated
# administrator. They do not create a second organization.

data "aws_caller_identity" "current" {}

resource "aws_cloudtrail_organization_delegated_admin_account" "security" {
  account_id = var.security_account_id

  lifecycle {
    precondition {
      condition     = data.aws_caller_identity.current.account_id == var.aws_account_id
      error_message = "aws_account_id must be the management account this root is applied in."
    }

    precondition {
      condition     = var.security_account_id != var.aws_account_id
      error_message = "The delegated administrator is the Security account, not the management account."
    }
  }
}

resource "aws_guardduty_organization_admin_account" "security" {
  admin_account_id = var.security_account_id
}

resource "aws_organizations_delegated_administrator" "access_analyzer" {
  account_id        = var.security_account_id
  service_principal = "access-analyzer.amazonaws.com"
}
