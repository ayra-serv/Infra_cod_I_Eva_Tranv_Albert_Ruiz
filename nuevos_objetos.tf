# ==============================================================================
# NUEVOS OBJETOS (ÍTEM I - PASO 5) - EVALUACIÓN FINAL TRANSVERSAL (AUY1103)
# ------------------------------------------------------------------------------
# Se activan con incorporar_objetos_nuevos = true en env/<ambiente>.tfvars.
# Ninguno requiere crear roles IAM ni recursos aws_s3_bucket (restricciones del
# Learner Lab: ver INFORME.md, incidencia 8).
#   1. Secrets Manager: credenciales de la base de datos RDS.
#   2. SSM Parameter Store: manifiesto JSON del despliegue del ambiente.
#   3. Monitoreo: tópico SNS + alarma CloudWatch de backends no saludables.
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
# 2. SSM Parameter Store: manifiesto del despliegue generado con jsonencode()
#    Verificable con: aws ssm get-parameter --name /<prefijo>/manifiesto
# ------------------------------------------------------------------------------
resource "aws_ssm_parameter" "manifiesto" {
  count = var.incorporar_objetos_nuevos ? 1 : 0

  name        = "/${local.prefijo}/manifiesto"
  description = "Manifiesto del despliegue del ambiente ${upper(var.environment)}"
  type        = "String"
  value = jsonencode({
    ambiente          = var.environment
    region            = var.region
    zonas             = local.azs_seleccionadas
    tipos_instancia   = var.tipos_instancia
    cantidad_backends = var.cantidad_backends
    url_web           = "http://${aws_lb.web.dns_name}"
    url_api           = "http://${aws_lb.api.dns_name}"
    reglas_publicas   = [for r in var.reglas_ingreso_publico : format("%s/%d", r.protocolo, r.puerto)]
  })

  tags = merge(local.tags_comunes, { Rol = "ManifiestoDespliegue" })
}

# ------------------------------------------------------------------------------
# 3. Monitoreo: alarma cuando algún backend del ALB API deja de estar saludable
# ------------------------------------------------------------------------------
resource "aws_sns_topic" "alertas" {
  count = var.incorporar_objetos_nuevos ? 1 : 0

  name = "${local.prefijo}-alertas"
  tags = merge(local.tags_comunes, { Rol = "Alertas" })
}

resource "aws_cloudwatch_metric_alarm" "backends_no_saludables" {
  count = var.incorporar_objetos_nuevos ? 1 : 0

  alarm_name          = "${local.prefijo}-api-backends-no-saludables"
  alarm_description   = "Hay instancias backend no saludables en el Target Group del ALB API (${upper(var.environment)})"
  namespace           = "AWS/ApplicationELB"
  metric_name         = "UnHealthyHostCount"
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 2
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"

  dimensions = {
    LoadBalancer = aws_lb.api.arn_suffix
    TargetGroup  = aws_lb_target_group.api.arn_suffix
  }

  alarm_actions = [aws_sns_topic.alertas[0].arn]
  ok_actions    = [aws_sns_topic.alertas[0].arn]

  tags = merge(local.tags_comunes, { Rol = "Monitoreo" })
}
