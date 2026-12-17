locals {
	account_id = data.aws_caller_identity.current.account_id

	# The permission blocks each pre-built policy is made of.
	pre_built_components = {
		static-site = ["s3", "cloudfront", "certificates"]
		web-api     = ["s3", "cloudfront", "certificates", "execution-roles", "lambda", "cloud-control", "log-groups"]
		events-api  = ["api-gateway", "certificates", "execution-roles", "lambda", "log-groups"]
	}

	components = toset(flatten([
		for policy in var.pre_built_deploy_policies : local.pre_built_components[policy]
	]))

	state_bucket_arns = (
		var.terraform_state_bucket == null
		? []
		: ["arn:aws:s3:::${var.terraform_state_bucket}", "arn:aws:s3:::${var.terraform_state_bucket}/*"]
	)

	state_key_pattern = (
		var.terraform_state_key_prefix == ""
		? "*"
		: "${trimsuffix(var.terraform_state_key_prefix, "/")}/*"
	)
}

################################################################################
# Self-protection: the role can't change itself or the OIDC provider
################################################################################

data "aws_iam_policy_document" "self_protection" {
	statement {
		sid       = "DenySelfModification"
		effect    = "Deny"
		actions   = ["iam:*"]
		# Built from known values rather than read from the resources, so `terraform plan` shows the whole policy.
		resources = [
			"arn:aws:iam::${local.account_id}:role${var.role_path}${var.role_name}",
			"arn:aws:iam::${local.account_id}:oidc-provider/${trimprefix(local.github_oidc_url, "https://")}",
		]
	}
}

################################################################################
# S3 (every bucket except the Terraform state bucket)
################################################################################

data "aws_iam_policy_document" "s3" {
	count = contains(local.components, "s3") ? 1 : 0

	statement {
		sid           = "S3"
		effect        = "Allow"
		actions       = ["s3:*"]
		resources     = var.terraform_state_bucket == null ? ["*"] : null
		not_resources = var.terraform_state_bucket == null ? null : local.state_bucket_arns
	}
}

################################################################################
# CloudFront
################################################################################

data "aws_iam_policy_document" "cloudfront" {
	count = contains(local.components, "cloudfront") ? 1 : 0

	statement {
		sid       = "CloudFront"
		effect    = "Allow"
		actions   = ["cloudfront:*"]
		resources = ["*"]
	}
}

################################################################################
# ACM certificates (us-east-1 for CloudFront, aws_region for API Gateway)
################################################################################

data "aws_iam_policy_document" "certificates" {
	count = contains(local.components, "certificates") ? 1 : 0

	statement {
		sid       = "Certificates"
		effect    = "Allow"
		actions   = ["acm:*"]
		resources = ["*"]

		condition {
			test     = "StringEquals"
			variable = "aws:RequestedRegion"
			values   = distinct(["us-east-1", var.aws_region])
		}
	}
}

################################################################################
# Lambda execution roles
################################################################################

data "aws_iam_policy_document" "execution_roles" {
	count = contains(local.components, "execution-roles") ? 1 : 0

	statement {
		sid    = "ExecutionRoles"
		effect = "Allow"
		actions = [
			"iam:CreateRole",
			"iam:DeleteRole",
			"iam:GetRole",
			"iam:UpdateRole",
			"iam:UpdateAssumeRolePolicy",
			"iam:TagRole",
			"iam:UntagRole",
			"iam:ListRoleTags",
			"iam:ListRolePolicies",
			"iam:ListAttachedRolePolicies",
			"iam:ListInstanceProfilesForRole",
			"iam:GetRolePolicy",
			"iam:PutRolePolicy",
			"iam:DeleteRolePolicy",
			"iam:AttachRolePolicy",
			"iam:DetachRolePolicy",
			"iam:PassRole",
		]
		resources = ["arn:aws:iam::${local.account_id}:role/*"]
	}

	statement {
		sid       = "ManagedPolicyRead"
		effect    = "Allow"
		actions   = ["iam:GetPolicy", "iam:GetPolicyVersion"]
		resources = ["*"]
	}
}

################################################################################
# Lambda (functions and Web Functions)
################################################################################

data "aws_iam_policy_document" "lambda" {
	count = contains(local.components, "lambda") ? 1 : 0

	statement {
		sid       = "Lambda"
		effect    = "Allow"
		actions   = ["lambda:*"]
		resources = ["*"]
	}
}

################################################################################
# Cloud Control (the awscc provider, used for Lambda Web Functions)
################################################################################

data "aws_iam_policy_document" "cloud_control" {
	count = contains(local.components, "cloud-control") ? 1 : 0

	statement {
		sid       = "CloudControl"
		effect    = "Allow"
		# Cloud Control API actions use the cloudformation prefix and take no resource ARNs.
		actions = [
			"cloudformation:CancelResourceRequest",
			"cloudformation:CreateResource",
			"cloudformation:DeleteResource",
			"cloudformation:GetResource",
			"cloudformation:GetResourceRequestStatus",
			"cloudformation:ListResourceRequests",
			"cloudformation:ListResources",
			"cloudformation:UpdateResource",
		]
		resources = ["*"]
	}
}

################################################################################
# CloudWatch log groups
################################################################################

data "aws_iam_policy_document" "log_groups" {
	count = contains(local.components, "log-groups") ? 1 : 0

	statement {
		sid       = "LogGroups"
		effect    = "Allow"
		actions   = ["logs:*"]
		resources = ["arn:aws:logs:${var.aws_region}:${local.account_id}:log-group:*"]
	}

	statement {
		sid       = "LogGroupsDescribe"
		effect    = "Allow"
		actions   = ["logs:DescribeLogGroups"]
		resources = ["*"]
	}
}

################################################################################
# API Gateway
################################################################################

data "aws_iam_policy_document" "api_gateway" {
	count = contains(local.components, "api-gateway") ? 1 : 0

	statement {
		sid       = "ApiGateway"
		effect    = "Allow"
		actions   = ["apigateway:*"]
		resources = ["arn:aws:apigateway:${var.aws_region}::/*"]
	}
}

################################################################################
# Terraform state (S3 backend with use_lockfile = true)
################################################################################

data "aws_iam_policy_document" "terraform_state" {
	count = var.terraform_state_bucket != null ? 1 : 0

	statement {
		sid       = "TerraformStateList"
		effect    = "Allow"
		actions   = ["s3:ListBucket"]
		resources = ["arn:aws:s3:::${var.terraform_state_bucket}"]

		dynamic "condition" {
			for_each = var.terraform_state_key_prefix == "" ? [] : [1]

			content {
				test     = "StringLike"
				variable = "s3:prefix"
				values   = [local.state_key_pattern]
			}
		}
	}

	statement {
		sid       = "TerraformStateReadWrite"
		effect    = "Allow"
		actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
		resources = ["arn:aws:s3:::${var.terraform_state_bucket}/${local.state_key_pattern}"]
	}
}

################################################################################
# The deploy policy: self-protection, every selected block, and Terraform state
################################################################################

data "aws_iam_policy_document" "deploy" {
	source_policy_documents = compact([
		data.aws_iam_policy_document.self_protection.json,
		try(data.aws_iam_policy_document.s3[0].json, ""),
		try(data.aws_iam_policy_document.cloudfront[0].json, ""),
		try(data.aws_iam_policy_document.certificates[0].json, ""),
		try(data.aws_iam_policy_document.execution_roles[0].json, ""),
		try(data.aws_iam_policy_document.lambda[0].json, ""),
		try(data.aws_iam_policy_document.cloud_control[0].json, ""),
		try(data.aws_iam_policy_document.log_groups[0].json, ""),
		try(data.aws_iam_policy_document.api_gateway[0].json, ""),
		try(data.aws_iam_policy_document.terraform_state[0].json, ""),
	])
}

resource "aws_iam_role_policy" "deploy" {
	name   = "${var.role_name}-deploy"
	role   = aws_iam_role.github_actions.id
	policy = data.aws_iam_policy_document.deploy.json

	lifecycle {
		# IAM limits a role's inline policies to 10,240 characters in total, whitespace excluded.
		precondition {
			condition = sum(concat(
				[length(jsonencode(jsondecode(data.aws_iam_policy_document.deploy.json)))],
				[for policy in values(var.custom_inline_policies) : length(jsonencode(jsondecode(policy)))],
			)) <= 10240
			error_message = "The role's inline policies exceed IAM's 10,240-character limit. Move custom policies to managed_policy_arns."
		}
	}
}
