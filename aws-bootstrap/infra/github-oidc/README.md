# AWS Bootstrap - GitHub Actions OIDC

Lets GitHub Actions workflows deploy to AWS without long-lived access keys.

Each workflow run exchanges a GitHub-issued OIDC token for short-lived credentials of an IAM role that trusts
only your repository, and optionally only one branch or environment.

## Contents

Terraform stack that configures GitHub Actions federation into AWS:

1. IAM OIDC identity provider for `token.actions.githubusercontent.com`
2. IAM role with a trust policy scoped to your repository
3. Optional pre-built deploy policies, managed policies, and custom inline
   policies

Use this once per AWS account. We recommend creating separate roles per environment (`github-actions-deployer-dev`, `github-actions-deployer-prod`, etc.).

## Usage

```shell
cd aws-bootstrap/infra/github-oidc
cp terraform.tfvars.example terraform.tfvars
terraform init
terraform apply
terraform output github_secret_value
```

Store the role ARN in GitHub:

```text
AWS_ROLE_ARN_DEV=<github_secret_value output>
```

Your workflow must request an OIDC token and assume the role:

```yaml
permissions:
  id-token: write

steps:
  - uses: aws-actions/configure-aws-credentials@v4
    with:
      role-to-assume: ${{ secrets.AWS_ROLE_ARN_DEV }}
      role-session-name: github-actions-dev
      aws-region: eu-west-1
```

## Trust policy modes

Set **one** of these patterns in `terraform.tfvars`:

| Setting                          | Trust scope                                                                      |
| -------------------------------- | -------------------------------------------------------------------------------- |
| `github_environment = "dev"`     | Only workflows using the GitHub `dev` environment (requires GitHub Pro or above) |
| `github_ref = "refs/heads/main"` | Only workflows on `main`                                                         |
| Neither set                      | Any workflow in the repository                                                   |

## Immutable subjects

A repository that uses GitHub's immutable OIDC subjects sends the owner and repository IDs in the `sub` claim, for
example `repo:Miguel-Henriques@49489051/blog@1356089375:ref:refs/heads/main`. Set `github_repository` in the same
form:

```hcl
github_repository = "Miguel-Henriques@49489051/blog@1356089375"
```

The repository's subject format and prefix are listed by:

```shell
gh api repos/OWNER/NAME/actions/oidc/customization/sub
```

## Existing OIDC provider

AWS allows only one GitHub OIDC provider per account. If it already exists, set:

```hcl
create_oidc_provider = false
```

Terraform will look up the existing provider and attach the new role to it.

## Permissions

Role permissions are the union of three additive layers:

1. **Pre-built deploy policies** (`pre_built_deploy_policies`): the minimum to deploy a given kind of service
2. **Managed policies** (`managed_policy_arns`)
3. **Custom inline policies** (`custom_inline_policies`): anything specific to your service

When `terraform_state_bucket` is set, the role may also read and write Terraform state.

### Pre-built deploy policies

| Policy        | For                                              | Grants                                                                                              |
| ------------- | ------------------------------------------------ | --------------------------------------------------------------------------------------------------- |
| `static-site` | A static site behind CloudFront                  | S3, CloudFront, ACM certificates                                                                    |
| `web-api`     | An API on Lambda Web Functions behind CloudFront | S3, CloudFront, ACM certificates, Lambda, Cloud Control, IAM execution roles, CloudWatch log groups |
| `events-api`  | An API on API Gateway and Lambda functions       | API Gateway, Lambda, IAM execution roles, CloudWatch log groups, ACM certificates                   |

Combine them for a service with several parts, for example a site and its API:

```hcl
pre_built_deploy_policies = ["static-site", "web-api"]
```

The selected policies are merged into one inline policy, `<role_name>-deploy`. It also denies the role any change to
itself and to the GitHub OIDC provider. A role's inline policies may total 10,240 characters; `terraform plan` fails if
they exceed it.

### Terraform state

For workflows that run `terraform apply` with an S3 backend (`use_lockfile = true`):

```hcl
terraform_state_bucket     = "123456789012-myapp-tf-backend"
terraform_state_key_prefix = "dev/"
```

The role may read and write state and lock files under `terraform_state_key_prefix`, or the whole bucket when it is
empty. The pre-built S3 permissions exclude the state bucket, so each environment's role reaches only its own state.

### Managed and custom policies

```hcl
managed_policy_arns = [
  "arn:aws:iam::123456789012:policy/my-shared-deploy-baseline",
]

custom_inline_policies = {
  config = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["ssm:*"]
      Resource = ["arn:aws:ssm:eu-west-1:123456789012:parameter/myapp-dev/*"]
    }]
  })
}
```

## One role per environment

Create one role per environment, each in its own state. With local state, use a workspace per environment:

```shell
cd aws-bootstrap/infra/github-oidc
terraform init

terraform workspace new myapp-dev
terraform apply -var-file=myapp-dev.tfvars
terraform output -raw github_actions_role_arn

terraform workspace new myapp-prod
terraform apply -var-file=myapp-prod.tfvars
terraform output -raw github_actions_role_arn
```

`myapp-dev.tfvars`:

```hcl
github_repository          = "owner/myapp"
github_environment         = "dev"
role_name                  = "github-actions-deployer-myapp-dev"
create_oidc_provider       = true
pre_built_deploy_policies  = ["static-site", "web-api"]
terraform_state_bucket     = "123456789012-myapp-tf-backend"
terraform_state_key_prefix = "dev/"
```

`myapp-prod.tfvars`:

```hcl
github_repository          = "owner/myapp"
github_environment         = "prod"
role_name                  = "github-actions-deployer-myapp-prod"
create_oidc_provider       = false
pre_built_deploy_policies  = ["static-site", "web-api"]
terraform_state_bucket     = "123456789012-myapp-tf-backend"
terraform_state_key_prefix = "prod/"
```

Store each role ARN in its GitHub environment (Settings → Environments), for example as the variable
`AWS_DEPLOY_ROLE_ARN`, and assume it from a job that uses that environment:

```yaml
jobs:
  deploy:
    environment: dev
    permissions:
      id-token: write
      contents: read
    steps:
      - uses: aws-actions/configure-aws-credentials@v4
        with:
          role-to-assume: ${{ vars.AWS_DEPLOY_ROLE_ARN }}
          aws-region: eu-west-1
```

## Cost

IAM OIDC providers, roles, and STS federation have no separate charge. You
pay only for the AWS APIs and resources the workflow uses after authentication.
