terraform {
  required_version = ">= 1.10.0"

  # state は、Terraform の外で作成した PoC 専用バケットに保存する。
  # use_lockfile は、DynamoDB の代わりに S3 のロックファイルを使う（Terraform 1.10 以降）。
  backend "s3" {
    bucket       = "rhel10-poc-tfstate-2477ffd4"
    key          = "image-builder/terraform.tfstate"
    region       = "ap-northeast-1"
    encrypt      = true
    use_lockfile = true
    profile      = "default"
  }

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region  = "ap-northeast-1"
  profile = "default"
}
