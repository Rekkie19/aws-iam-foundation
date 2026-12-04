# GitHub Actions workflow sketch

This is documentation for the dev plan and deploy roles and for the prod deploy role. It is not a workflow. [`.github/workflows/pr-ci.yml`](../.github/workflows/pr-ci.yml) is static: no AWS credentials and no OIDC. Do not copy this sketch into `.github/workflows/` until a later change intentionally assumes these roles.

The role ARN is a GitHub Actions **variable**, not a secret. Do not hardcode an account ID in the workflow. Set `AWS_DEV_PLAN_ROLE_ARN`, `AWS_DEV_DEPLOY_ROLE_ARN`, and `AWS_REGION` in the repository variables after the dev apply, from `terraform output -raw`. Set `AWS_PROD_DEPLOY_ROLE_ARN` as an **environment variable** on the GitHub environment `prod`, not as a repository variable. Environment variables are visible only to a job that sets `environment: prod`. The required settings for that environment are in [github-environments.md](github-environments.md).

`aws:SourceIp` is not usable for GitHub-hosted runners. Those addresses are shared and they change. The prod environment rules are the gate.

`aws-actions/configure-aws-credentials` is pinned to the v6.3.0 commit. Dependabot can bump that pin when the workflow exists. `permissions` must grant `id-token: write` or GitHub will not mint the OIDC token. `contents: read` is enough to check out the ref.

`pull_request` assumes `gha-dev-plan`. A push to `main` assumes `gha-dev-deploy`, then a prod job that needs that apply job and sets `environment: prod` assumes `gha-prod-deploy`. Do not switch the plan job to `pull_request_target`. That event runs in the base repository and can mint an OIDC token for a fork's code. Do not put the prod job on a pull request event.

```yaml
name: dev

on:
  pull_request:
  push:
    branches:
      - main

permissions:
  id-token: write
  contents: read

jobs:
  plan:
    if: github.event_name == 'pull_request'
    runs-on: ubuntu-latest
    steps:
      - name: Configure AWS credentials
        uses: aws-actions/configure-aws-credentials@e1253824e5c10ff9df46874f81ed3ec929e19cfd # v6.3.0
        with:
          role-to-assume: ${{ vars.AWS_DEV_PLAN_ROLE_ARN }}
          aws-region: ${{ vars.AWS_REGION }}
          role-session-name: gha-dev-plan

  deploy:
    if: github.event_name == 'push' && github.ref == 'refs/heads/main'
    runs-on: ubuntu-latest
    steps:
      - name: Configure AWS credentials
        uses: aws-actions/configure-aws-credentials@e1253824e5c10ff9df46874f81ed3ec929e19cfd # v6.3.0
        with:
          role-to-assume: ${{ vars.AWS_DEV_DEPLOY_ROLE_ARN }}
          aws-region: ${{ vars.AWS_REGION }}
          role-session-name: gha-dev-deploy

  prod:
    if: github.event_name == 'push' && github.ref == 'refs/heads/main'
    needs: deploy
    runs-on: ubuntu-latest
    environment: prod
    steps:
      - name: Configure AWS credentials
        uses: aws-actions/configure-aws-credentials@e1253824e5c10ff9df46874f81ed3ec929e19cfd # v6.3.0
        with:
          role-to-assume: ${{ vars.AWS_PROD_DEPLOY_ROLE_ARN }}
          aws-region: ${{ vars.AWS_REGION }}
          role-session-name: gha-prod-deploy
```

For this repository, `example-org` and `example-repo` in the Terraform example become the GitHub owner and `aws-iam-foundation`. The workflow still reads the role ARN from a variable, so the owner name is not written into the workflow.
