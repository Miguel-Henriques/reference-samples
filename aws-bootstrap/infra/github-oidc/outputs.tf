output "github_oidc_provider_arn" {
	description = "ARN of the GitHub OIDC identity provider."
	value       = local.github_oidc_provider_arn
}

output "github_actions_role_arn" {
	description = "ARN of the IAM role GitHub Actions should assume."
	value       = aws_iam_role.github_actions.arn
}

output "github_actions_role_name" {
	description = "Name of the IAM role GitHub Actions should assume."
	value       = aws_iam_role.github_actions.name
}

output "github_secret_value" {
	description = "Value to store in AWS_ROLE_ARN_* GitHub secrets."
	value       = aws_iam_role.github_actions.arn
}

output "trust_policy_subjects" {
	description = "GitHub OIDC sub claim patterns enforced by the role trust policy."
	value = var.github_environment != null ? [
		"repo:${var.github_repository}:environment:${var.github_environment}",
		] : var.github_ref != null ? [
		"repo:${var.github_repository}:ref:${var.github_ref}",
		] : [
		"repo:${var.github_repository}:*",
	]
}

output "pre_built_deploy_policies" {
	description = "Pre-built deploy policies attached to the role."
	value       = sort(tolist(var.pre_built_deploy_policies))
}

output "attached_managed_policy_arns" {
	description = "Managed policy ARNs attached to the role."
	value       = sort(tolist(var.managed_policy_arns))
}

output "attached_custom_inline_policy_names" {
	description = "Custom inline policy names attached to the role."
	value       = sort(keys(var.custom_inline_policies))
}
