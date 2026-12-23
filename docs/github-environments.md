# GitHub environments

The prod deploy role trusts one subject: `repo:ORG/REPO:environment:prod`. GitHub will mint that subject for any workflow job that sets `environment: prod` and is allowed to run there. The environment protection rules are what stop an unreviewed push from assuming `gha-prod-deploy`.

This repository does not create the environment. GitHub has no Terraform resource for it here. Create it in the repository settings, under Environments, with the name `prod`. The name has to be `prod`. A name of `production` would not match the trust policy.

## Required settings for `prod`

- **Required reviewers:** `@Rekkie19`. A job that uses this environment waits until that review is approved.
- **Prevent self-review:** enabled. The person who triggered the workflow cannot approve their own deployment.
- **Deployment branches:** selected branches, `main` only. A workflow on any other ref cannot enter this environment, so it cannot receive the `environment:prod` subject.
- **Environment variable** `AWS_PROD_DEPLOY_ROLE_ARN`: the value of `terraform output -raw deploy_role_arn` from [github-oidc-prod](../github-oidc-prod). This is a variable, not a secret. Environment variables are visible only to jobs that set `environment: prod`. Do not copy the ARN into a repository variable. A repository variable is available to pull request jobs.

Enabling "Prevent self-review" with `@Rekkie19` as the sole required reviewer will block you from approving your own deployments. If you are working solo, either add a second reviewer or leave "Prevent self-review" unchecked until a second maintainer joins.

Leave the wait timer off unless a later change asks for one. Do not add deployment secrets for the role ARN.

## What the job looks like

The sketch in [github-oidc-workflow.md](github-oidc-workflow.md) has a `prod` job with `needs` on the dev apply job and `environment: prod`. That file is documentation. There is no deploy workflow under `.github/workflows/`.

`permissions` on that future workflow must include `id-token: write`. Without it GitHub will not mint the OIDC token. `contents: read` is enough to check out the ref.

## Source IP

Do not add `aws:SourceIp` to the role trust policy. GitHub-hosted runners use shared addresses that change. A condition on source IP would reject a valid runner or would allow a range too wide to mean anything. The environment rules above are the control that a source IP condition cannot be.
