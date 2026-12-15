terraform {
  # >= 1.10 por el bloqueo nativo de estado en S3 (use_lockfile)
  required_version = ">= 1.10.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
    http = {
      source  = "hashicorp/http"
      version = "~> 3.4"
    }
  }

  # Backend remoto S3 con configuración parcial: bucket, key, región y bloqueo se
  # entregan en backend.hcl (terraform init -backend-config=backend.hcl), ya que
  # el bloque backend no admite variables. Cada workspace (dev, qa, staging,
  # prod) guarda su estado en env:/<workspace>/<key> dentro del mismo bucket.
  backend "s3" {}
}

provider "aws" {
  region = var.region

  default_tags {
    tags = local.tags_comunes
  }
}
