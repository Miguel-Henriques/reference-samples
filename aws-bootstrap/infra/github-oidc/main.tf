locals {
	github_oidc_url = "https://token.actions.githubusercontent.com"
}

data "aws_caller_identity" "current" {}

data "tls_certificate" "github_actions" {
	url = local.github_oidc_url
}

resource "aws_iam_openid_connect_provider" "github_actions" {
	count = var.create_oidc_provider ? 1 : 0

	url             = local.github_oidc_url
	client_id_list  = ["sts.amazonaws.com"]
	thumbprint_list = [data.tls_certificate.github_actions.certificates[0].sha1_fingerprint]

	tags = var.tags
}

data "aws_iam_openid_connect_provider" "github_actions" {
	count = var.create_oidc_provider ? 0 : 1

	url = local.github_oidc_url
}

locals {
	github_oidc_provider_arn = (
		var.create_oidc_provider
		? aws_iam_openid_connect_provider.github_actions[0].arn
		: data.aws_iam_openid_connect_provider.github_actions[0].arn
	)
}

data "aws_iam_policy_document" "github_actions_assume_role" {
	statement {
		effect  = "Allow"
		actions = ["sts:AssumeRoleWithWebIdentity"]

		principals {
			type        = "Federated"
			identifiers = [local.github_oidc_provider_arn]
		}

		condition {
			test     = "StringEquals"
			variable = "token.actions.githubusercontent.com:aud"
			values   = ["sts.amazonaws.com"]
		}

		dynamic "condition" {
			for_each = var.github_environment != null ? [1] : []

			content {
				test     = "StringEquals"
				variable = "token.actions.githubusercontent.com:sub"
				values = [
					"repo:${var.github_repository}:environment:${var.github_environment}",
				]
			}
		}

		dynamic "condition" {
			for_each = (
				var.github_environment == null && var.github_ref != null
				? [1]
				: []
			)

			content {
				test     = "StringEquals"
				variable = "token.actions.githubusercontent.com:sub"
				values = [
					"repo:${var.github_repository}:ref:${var.github_ref}",
				]
			}
		}

		dynamic "condition" {
			for_each = (
				var.github_environment == null && var.github_ref == null
				? [1]
				: []
			)

			content {
				test     = "StringLike"
				variable = "token.actions.githubusercontent.com:sub"
				values   = ["repo:${var.github_repository}:*"]
			}
		}

		dynamic "condition" {
			for_each = var.github_repository_owner_id != null ? [1] : []

			content {
				test     = "StringEquals"
				variable = "token.actions.githubusercontent.com:repository_owner_id"
				values   = [var.github_repository_owner_id]
			}
		}
	}
}

resource "aws_iam_role" "github_actions" {
	name                 = var.role_name
	path                 = var.role_path
	assume_role_policy   = data.aws_iam_policy_document.github_actions_assume_role.json
	max_session_duration = var.role_max_session_duration

	tags = var.tags
}

resource "aws_iam_role_policy_attachment" "managed" {
	for_each = var.managed_policy_arns

	role       = aws_iam_role.github_actions.name
	policy_arn = each.value
}

resource "aws_iam_role_policy" "custom" {
	for_each = var.custom_inline_policies

	name   = each.key
	role   = aws_iam_role.github_actions.id
	policy = each.value
}
