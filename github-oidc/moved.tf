# Milestone 7 created these resources in this root. Milestone 9 moved the
# shared role logic into modules/github-oidc-roles. These blocks retarget
# existing state. A fresh apply ignores them. The boundary policy stays at
# module.boundary and is not listed here.
#
# The next plan against a state file from milestone 7 should report moves,
# not destroy and create, for the provider, both roles, the ReadOnlyAccess
# attachment, and the three inline policies.

moved {
  from = aws_iam_openid_connect_provider.github
  to   = module.roles.aws_iam_openid_connect_provider.github
}

moved {
  from = data.aws_caller_identity.current
  to   = module.roles.data.aws_caller_identity.current
}

moved {
  from = aws_iam_role.plan
  to   = module.roles.aws_iam_role.plan[0]
}

moved {
  from = aws_iam_role.deploy
  to   = module.roles.aws_iam_role.deploy
}

moved {
  from = aws_iam_role_policy_attachment.managed["plan"]
  to   = module.roles.aws_iam_role_policy_attachment.managed["plan"]
}

moved {
  from = aws_iam_role_policy.plan_state
  to   = module.roles.aws_iam_role_policy.plan_state[0]
}

moved {
  from = aws_iam_role_policy.deploy_state
  to   = module.roles.aws_iam_role_policy.deploy_state
}

moved {
  from = aws_iam_role_policy.deploy_actions
  to   = module.roles.aws_iam_role_policy.deploy_actions
}
