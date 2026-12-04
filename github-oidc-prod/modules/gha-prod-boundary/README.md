# GhaProdBoundary

Customer-managed permissions boundary for `gha-prod-deploy`.

The [`github-oidc-prod`](../..) root calls this module in the prod account. Apply that root. Do not apply this directory on its own: it has no provider and no backend.

The document is [`boundary/gha-prod-boundary.json`](../../boundary/gha-prod-boundary.json). It starts from the dev boundary and adds three denies: scheduling KMS key deletion or disabling a key, deleting or stopping a CloudTrail trail, and deleting state-bucket object versions. `Allow *` is still the ceiling a boundary needs. The ARN in the document uses an account wildcard, not an account ID.

The policy name must stay `GhaProdBoundary` unless the JSON and `boundary_policy_name` change together. A precondition fails the plan when they diverge.
