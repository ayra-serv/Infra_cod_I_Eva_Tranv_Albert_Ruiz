# ==============================================================================
# RED Y SEGURIDAD - EVALUACIÓN FINAL TRANSVERSAL (AUY1103)
# ==============================================================================

# Guarda de precondiciones de infraestructura
resource "terraform_data" "guardas_validacion" {
  input = var.environment

  lifecycle {
    precondition {
      condition     = terraform.workspace == var.environment
      error_message = "Workspace activo '${terraform.workspace}' no coincide con el ambiente configurado '${var.environment}'. Ejecute: terraform workspace select ${var.environment}"
    }

    precondition {
      condition = !local.es_prod || !anytrue([
        for t in local.tipos_ec2 : can(regex("^t[23]\\.(nano|micro)$", t))
      ])
      error_message = "Politica corporativa violada: En el ambiente de produccion (prod) no se permite el uso de instancias micro o nano."
    }

    precondition {
      condition     = length(local.azs_validas) >= var.cantidad_zonas
      error_message = "La region ${var.region} no tiene ${var.cantidad_zonas} zonas que ofrezcan los tipos ${join(", ", local.tipos_ec2)}."
    }
  }
}

# ------------------------------------------------------------------------------
# Módulo VPC del Registro Público Oficial (terraform-aws-modules/vpc/aws)
# ------------------------------------------------------------------------------
module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "~> 5.8"

  name = "${local.prefijo}-vpc"
  cidr = var.vpc_cidr

  azs              = local.azs_seleccionadas
  public_subnets   = local.subredes_publicas
  private_subnets  = local.subredes_privadas
  database_subnets = local.subredes_datos

  create_database_subnet_group       = var.crear_subred_datos
  database_subnet_group_name         = "${local.prefijo}-db-subnets"
  create_database_subnet_route_table = var.crear_subred_datos

  # NAT Gateway condicional según la política del ambiente (solo prod, uno solo)
  enable_nat_gateway     = local.politica.nat_gateway
  single_nat_gateway     = true
  one_nat_gateway_per_az = false

  enable_dns_hostnames    = true
  enable_dns_support      = true
  map_public_ip_on_launch = true

  tags = local.tags_comunes
}

# ------------------------------------------------------------------------------
# Security Groups de los ALB: política pública parametrizada (var.reglas_ingreso_publico)
# ------------------------------------------------------------------------------
resource "aws_security_group" "alb" {
  for_each = toset(["web", "api"])

  name        = "${local.prefijo}-alb-${each.key}-sg"
  description = "Politica de ingreso publico parametrizada hacia ALB ${upper(each.key)}"
  vpc_id      = module.vpc.vpc_id

  dynamic "ingress" {
    for_each = var.reglas_ingreso_publico
    content {
      description = ingress.value.descripcion
      from_port   = ingress.value.puerto
      to_port     = ingress.value.puerto
      protocol    = ingress.value.protocolo
      cidr_blocks = ingress.value.cidr_blocks
    }
  }

  egress {
    description = "Trafico de salida sin restricciones"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(local.tags_comunes, { Name = "${local.prefijo}-alb-${each.key}-sg" })
}

# ------------------------------------------------------------------------------
# Security Groups de las instancias EC2 (Web y Backends API)
# HTTP solo desde su ALB + regla SSH administrativa condicional
# ------------------------------------------------------------------------------
resource "aws_security_group" "ec2" {
  for_each = toset(["web", "api"])

  name        = "${local.prefijo}-ec2-${each.key}-sg"
  description = "HTTP desde ALB ${upper(each.key)} y SSH administrativo condicional"
  vpc_id      = module.vpc.vpc_id

  ingress {
    description     = "HTTP exclusivamente desde el ALB ${upper(each.key)}"
    from_port       = 80
    to_port         = 80
    protocol        = "tcp"
    security_groups = [aws_security_group.alb[each.key].id]
  }

  dynamic "ingress" {
    for_each = local.reglas_admin
    content {
      description = ingress.value.descripcion
      from_port   = ingress.value.puerto
      to_port     = ingress.value.puerto
      protocol    = ingress.value.protocolo
      cidr_blocks = ingress.value.cidr_blocks
    }
  }

  egress {
    description = "Salida total a Internet"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(local.tags_comunes, { Name = "${local.prefijo}-ec2-${each.key}-sg" })
}

# ------------------------------------------------------------------------------
# Security Group: Base de Datos RDS MySQL (Opcional según var.crear_subred_datos)
# ------------------------------------------------------------------------------
resource "aws_security_group" "rds" {
  count       = var.crear_subred_datos ? 1 : 0
  name        = "${local.prefijo}-rds-sg"
  description = "Acceso MySQL 3306 permitido solo desde capas de aplicacion"
  vpc_id      = module.vpc.vpc_id

  ingress {
    description     = "MySQL desde servidores web y backend API"
    from_port       = 3306
    to_port         = 3306
    protocol        = "tcp"
    security_groups = [for sg in aws_security_group.ec2 : sg.id]
  }

  egress {
    description = "Salida de base de datos"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(local.tags_comunes, { Name = "${local.prefijo}-rds-sg" })
}
