terraform {
  required_version = ">= 1.5"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }

  # Remote state. Bootstrap the bucket ONCE by hand — Terraform can't store
  # state about the bucket inside the bucket it hasn't created yet. See
  # docs/AWS_SETUP.md. Backend blocks cannot use variables, so these are
  # hardcoded; override with -backend-config if you fork this.
  backend "s3" {
    bucket       = "CHANGE-ME-nextfill-tfstate-ACCOUNTID"
    key          = "nextfill/terraform.tfstate"
    region       = "us-east-1"
    use_lockfile = true # S3 conditional writes; replaces the old DynamoDB table
    encrypt      = true
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project   = "nextfill"
      ManagedBy = "terraform"
    }
  }
}
