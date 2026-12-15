terraform {
	required_version = ">= 1.6.0"

	required_providers {
		aws = {
			source  = "hashicorp/aws"
			version = "~> 5.60"
		}
		tls = {
			source  = "hashicorp/tls"
			version = "~> 4.0"
		}
	}
}

provider "aws" {
	region = var.aws_region

	default_tags {
		tags = merge(
			{
				ManagedBy = "Terraform"
				Project   = "aws-bootstrap-github-oidc"
			},
			var.tags,
		)
	}
}
