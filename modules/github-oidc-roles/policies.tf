resource "aws_iam_role_policy_attachment" "managed" {
  for_each = local.managed_policy_attachments

  role       = each.value.role
  policy_arn = each.value.policy_arn

  depends_on = [aws_iam_role.plan]
}

resource "aws_iam_role_policy" "plan_state" {
  count = var.create_plan_role ? 1 : 0

  name   = "${var.plan_role_name}-state"
  role   = aws_iam_role.plan[0].id
  policy = local.plan_state_policy
}

resource "aws_iam_role_policy" "deploy_state" {
  name   = "${var.deploy_role_name}-state"
  role   = aws_iam_role.deploy.id
  policy = local.deploy_state_policy
}

resource "aws_iam_role_policy" "deploy_actions" {
  name   = "${var.deploy_role_name}-actions"
  role   = aws_iam_role.deploy.id
  policy = local.deploy_actions_policy
}
