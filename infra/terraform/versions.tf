terraform {
  required_version = ">= 1.11"

  # Remote state in S3 with native S3 locking (no DynamoDB table needed).
  # Bucket/region are passed at init time:  terraform init -backend-config=backend.hcl
  backend "s3" {
    key          = "carelink/eks/terraform.tfstate"
    encrypt      = true
    use_lockfile = true
  }

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.75"
    }
    helm = {
      source  = "hashicorp/helm"
      version = "~> 3.3"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 3.6"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }
}
