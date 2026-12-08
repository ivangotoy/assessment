terraform {
  # bucket and dynamodb_table come from: terraform init -backend-config=backend.hcl
  backend "s3" {
    key     = "hardened-server/terraform.tfstate"
    region  = "us-east-1"
    encrypt = true
  }
}

provider "aws" {
  region = "us-east-1"
}
