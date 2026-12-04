# GitHub OIDC roles

Shared provider, trust policy, and role policies for the dev and prod GitHub Actions roots.

[`github-oidc`](../../github-oidc) calls this module with a plan role and a deploy role. [`github-oidc-prod`](../../github-oidc-prod) calls it with `create_plan_role = false` and `prod_trust = true`, so the only subject is `repo:ORG/REPO:environment:prod`.

This directory has no provider and no backend. Apply the root, not this module.

The dev root keeps `moved` blocks so an existing state file adopts the new addresses instead of destroying the roles. The boundary policy stays in the calling root. Its address does not change.
