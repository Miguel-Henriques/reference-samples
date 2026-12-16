variable "aws_region" {
	description = "AWS region used for the provider."
	type        = string
	default     = "eu-west-1"
}

variable "create_oidc_provider" {
	description = "Create the GitHub OIDC provider. Set false if it already exists."
	type        = bool
	default     = true
}

variable "github_repository" {
	description = "GitHub repository allowed to assume the role: owner/name, or owner@owner_id/name@repo_id for a repository that uses immutable OIDC subjects."
	type        = string

	validation {
		condition     = can(regex("^[^/@:]+(@[0-9]+)?/[^/@:]+(@[0-9]+)?$", var.github_repository))
		error_message = "Use owner/name, for example Miguel-Henriques/blog, or owner@owner_id/name@repo_id, for example Miguel-Henriques@49489051/blog@1356089375."
	}
}

variable "github_environment" {
	description = "GitHub Actions environment name. When set, only that environment may assume the role."
	type        = string
	default     = null
}

variable "github_ref" {
	description = "Git ref allowed to assume the role when github_environment is unset."
	type        = string
	default     = null
}

variable "github_repository_owner_id" {
	description = "Optional numeric GitHub org or user ID for an extra trust condition."
	type        = string
	default     = null
}

variable "role_name" {
	description = "Name of the IAM role GitHub Actions assumes."
	type        = string
	default     = "github-actions-deployer"

	validation {
		condition     = can(regex("^[\\w+=,.@-]{1,64}$", var.role_name))
		error_message = "Use a valid IAM role name."
	}
}

variable "role_path" {
	description = "IAM path for the deploy role."
	type        = string
	default     = "/"
}

variable "role_max_session_duration" {
	description = "Maximum session duration in seconds for assumed role credentials."
	type        = number
	default     = 3600

	validation {
		condition = (
			var.role_max_session_duration >= 900 &&
			var.role_max_session_duration <= 43200
		)
		error_message = "Session duration must be between 900 and 43200 seconds."
	}
}

variable "managed_policy_arns" {
	description = "Managed IAM policy ARNs attached to the deploy role. Additive to pre-built and custom inline policies."
	type        = set(string)
	default     = []
}

variable "pre_built_deploy_policies" {
	description = "Pre-built policies for the kind of service deployed: static-site, web-api, events-api. Additive to managed and custom inline policies."
	type        = set(string)
	default     = []

	validation {
		condition = alltrue([
			for policy in var.pre_built_deploy_policies :
			contains(["static-site", "web-api", "events-api"], policy)
		])
		error_message = "Supported pre-built deploy policies: static-site, web-api, events-api."
	}
}

variable "terraform_state_bucket" {
	description = "S3 bucket holding Terraform state. When set, the role may read and write state under terraform_state_key_prefix, and the pre-built S3 permissions exclude this bucket."
	type        = string
	default     = null
}

variable "terraform_state_key_prefix" {
	description = "State keys the role may use, e.g. \"dev/\". Empty for the whole bucket."
	type        = string
	default     = ""
}

variable "custom_inline_policies" {
	description = "Custom inline policy documents keyed by policy name. Additive to managed and pre-built policies."
	type        = map(string)
	default     = {}
}

variable "tags" {
	description = "Additional tags to apply to supported resources."
	type        = map(string)
	default     = {}
}
