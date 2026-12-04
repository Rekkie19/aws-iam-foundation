# AWS secures token.actions.githubusercontent.com with its trusted CA
# library. thumbprint_list is not a control for this issuer.
resource "aws_iam_openid_connect_provider" "github" {
  url             = "https://token.actions.githubusercontent.com"
  client_id_list  = ["sts.amazonaws.com"]
  thumbprint_list = var.thumbprint_list

  tags = {
    IdentityProvider = "github-actions"
  }
}
