# ==============================================================================
# BOOTSTRAP DEL BACKEND REMOTO - EVALUACIÓN FINAL TRANSVERSAL (AUY1103)
# ------------------------------------------------------------------------------
# Crea el bucket S3 que almacena el estado (tfstate) del proyecto principal.
# Se ejecuta UNA sola vez por cuenta AWS (el Learner Lab conserva los recursos
# entre sesiones). Su propio estado queda local porque el bucket aún no existe
# cuando se ejecuta (problema "huevo y gallina" del backend remoto).
# ==============================================================================

terraform {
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
  }
}

variable "region" {
  description = "Región del bucket de estado (debe ser us-east-1 o us-west-2 en el Learner Lab)"
  type        = string
  default     = "us-east-1"

  validation {
    condition     = contains(["us-east-1", "us-west-2"], var.region)
    error_message = "El Learner Lab solo autoriza us-east-1 o us-west-2."
  }
}

variable "permitir_borrado_forzado" {
  description = "Permite destruir el bucket aunque contenga versiones de estado (solo para limpieza final del lab)"
  type        = bool
  default     = false
}

provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Asignatura    = "AUY1103"
      Proposito     = "TerraformState"
      GestionadoPor = "Terraform"
    }
  }
}

# Sufijo aleatorio: los nombres de bucket S3 son globales y no se expone el Account ID
resource "random_id" "sufijo" {
  byte_length = 4
}

resource "aws_s3_bucket" "tfstate" {
  bucket        = format("auy1103-tfstate-%s", random_id.sufijo.hex)
  force_destroy = var.permitir_borrado_forzado
}

# Versionado: permite recuperar estados anteriores ante corrupción o errores
resource "aws_s3_bucket_versioning" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id

  versioning_configuration {
    status = "Enabled"
  }
}

# Cifrado en reposo del estado (puede contener contraseñas y ARNs)
resource "aws_s3_bucket_server_side_encryption_configuration" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# Bloqueo total de acceso público
resource "aws_s3_bucket_public_access_block" "tfstate" {
  bucket                  = aws_s3_bucket.tfstate.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

output "bucket" {
  description = "Nombre del bucket S3 del estado remoto"
  value       = aws_s3_bucket.tfstate.bucket
}

output "region" {
  description = "Región del bucket S3 del estado remoto"
  value       = var.region
}
