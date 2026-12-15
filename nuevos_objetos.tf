# ==============================================================================
# NUEVOS OBJETOS (ÍTEM I - PASO 5) - EVALUACIÓN FINAL TRANSVERSAL (AUY1103)
# ------------------------------------------------------------------------------
# Se activan con incorporar_objetos_nuevos = true en env/<ambiente>.tfvars.
# Ninguno requiere crear roles IAM (restricción del Learner Lab).
#   1. Secreto en Secrets Manager con las credenciales de la base de datos RDS:
#      la contraseña deja de vivir solo en el output/estado y queda disponible
#      para las aplicaciones de forma centralizada.
#   2. Bucket S3 privado de la aplicación (versionado + cifrado) con un
#      manifiesto JSON que describe el despliegue del ambiente.
# ==============================================================================

locals {
  crear_secreto_bd = var.incorporar_objetos_nuevos && var.crear_subred_datos
}

resource "random_id" "sufijo_app" {
  byte_length = 3
}

# ------------------------------------------------------------------------------
# 1. Secrets Manager: credenciales de la base de datos
# ------------------------------------------------------------------------------
resource "aws_secretsmanager_secret" "bd" {
  count = local.crear_secreto_bd ? 1 : 0

  name        = "${local.prefijo}/rds/credenciales-${random_id.sufijo_app.hex}"
  description = "Credenciales de la base de datos MySQL del ambiente ${upper(var.environment)}"

  # Borrado inmediato: permite destroy/apply repetidos en el lab sin conflicto de nombre
  recovery_window_in_days = 0

  tags = merge(local.tags_comunes, { Rol = "CredencialesBD" })
}

resource "aws_secretsmanager_secret_version" "bd" {
  count = local.crear_secreto_bd ? 1 : 0

  secret_id = aws_secretsmanager_secret.bd[0].id
  secret_string = jsonencode({
    engine   = "mysql"
    host     = aws_db_instance.this[0].address
    port     = aws_db_instance.this[0].port
    dbname   = aws_db_instance.this[0].db_name
    username = aws_db_instance.this[0].username
    password = random_password.db.result
  })
}

# ------------------------------------------------------------------------------
# 2. Bucket S3 privado de la aplicación
# ------------------------------------------------------------------------------
resource "aws_s3_bucket" "app" {
  count = var.incorporar_objetos_nuevos ? 1 : 0

  # Nombre global único, en minúsculas y <= 63 caracteres
  bucket        = substr(lower(format("%s-app-%s", local.prefijo, random_id.sufijo_app.hex)), 0, 63)
  force_destroy = true # Permite el destroy del ambiente aunque el bucket tenga objetos

  tags = merge(local.tags_comunes, { Rol = "AlmacenamientoApp" })
}

resource "aws_s3_bucket_versioning" "app" {
  count  = var.incorporar_objetos_nuevos ? 1 : 0
  bucket = aws_s3_bucket.app[0].id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "app" {
  count  = var.incorporar_objetos_nuevos ? 1 : 0
  bucket = aws_s3_bucket.app[0].id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "app" {
  count  = var.incorporar_objetos_nuevos ? 1 : 0
  bucket = aws_s3_bucket.app[0].id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Manifiesto del despliegue generado con jsonencode(): sirve como evidencia
# verificable del ambiente (aws s3 cp s3://<bucket>/manifiesto.json -)
resource "aws_s3_object" "manifiesto" {
  count = var.incorporar_objetos_nuevos ? 1 : 0

  bucket       = aws_s3_bucket.app[0].id
  key          = "manifiesto.json"
  content_type = "application/json"
  content = jsonencode({
    ambiente          = var.environment
    region            = var.region
    zonas             = local.azs_seleccionadas
    tipos_instancia   = var.tipos_instancia
    cantidad_backends = var.cantidad_backends
    url_web           = "http://${aws_lb.web.dns_name}"
    url_api           = "http://${aws_lb.api.dns_name}"
    reglas_publicas   = [for r in var.reglas_ingreso_publico : format("%s/%d", r.protocolo, r.puerto)]
  })

  depends_on = [aws_s3_bucket_public_access_block.app]
}
