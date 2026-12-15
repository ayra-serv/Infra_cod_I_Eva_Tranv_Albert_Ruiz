# ==============================================================================
# BASE DE DATOS RDS MYSQL PERSISTENTE - EVALUACIÓN FINAL TRANSVERSAL (AUY1103)
# ==============================================================================

resource "random_password" "db" {
  length  = 16
  special = false
}

# Generador de identificador aleatorio único para el snapshot final
resource "random_id" "snapshot" {
  byte_length = 3
}

resource "aws_db_instance" "this" {
  count = var.crear_subred_datos ? 1 : 0

  identifier        = "${local.prefijo}-db"
  engine            = "mysql"
  engine_version    = "8.0"
  instance_class    = var.tipos_instancia.base_datos
  allocated_storage = 20
  storage_type      = "gp2"

  # Si se restaura desde un snapshot no se especifican db_name ni username
  db_name  = var.snapshot_restauracion == null ? "appdb" : null
  username = var.snapshot_restauracion == null ? "admin" : null
  password = random_password.db.result

  db_subnet_group_name   = module.vpc.database_subnet_group_name
  vpc_security_group_ids = [aws_security_group.rds[0].id]
  publicly_accessible    = false
  apply_immediately      = true

  # ----------------------------------------------------------------------------
  # Parametrización y Condiciones por Ambiente (Etapa 3 y Etapa 4)
  # ----------------------------------------------------------------------------
  # Multi-AZ y Deletion Protection según local.politica (lookup por ambiente)
  multi_az            = local.politica.multi_az
  deletion_protection = local.rds_deletion_protection

  # Retención de backups parametrizada por ambiente (tfvars)
  backup_retention_period = var.retencion_backups_dias

  # ----------------------------------------------------------------------------
  # Ciclo de Persistencia de Datos (Etapa 5)
  # ----------------------------------------------------------------------------
  # 1. Restauración desde snapshot previo si la variable está definida
  snapshot_identifier = var.snapshot_restauracion

  # 2. Creación condicional de snapshot final al destruir
  skip_final_snapshot       = local.rds_skip_final_snapshot
  final_snapshot_identifier = "${local.prefijo}-final-${random_id.snapshot.hex}"
  copy_tags_to_snapshot     = true

  tags = merge(
    local.tags_comunes,
    {
      Name = "${local.prefijo}-db"
      Rol  = "BaseDatosMySQL"
    }
  )
}
