terraform {
  required_version = "~> 1.16"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
  backend "s3" {
    bucket       = "watt-next-tfstate-312ed0895b5791b105bba3b716" # literal: backends can't use variables
    key          = "watt-next/lab/eks.tfstate"                    # its own state, separate from infra
    region       = "eu-west-3"
    use_lockfile = true
  }
}

provider "aws" {
  region = "eu-west-3"
  default_tags {
    tags = {
      Project   = "watt-next"
      Lifecycle = "lab-destroy-same-day" # anyone seeing this knows it's throwaway
      ManagedBy = "terraform"
    }
  }
}
