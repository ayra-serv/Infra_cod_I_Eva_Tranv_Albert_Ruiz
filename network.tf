# ==============================================================================
# RED Y SEGURIDAD - EVALUACIÓN PARCIAL N° 3 (AUY1103)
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
      condition     = var.environment != "prod" || !can(regex("^t[23]\\.(nano|micro)$", local.tipo_instancia))
      error_message = "Politica corporativa violada: En el ambiente de produccion (prod) no se permite el uso de instancias micro o nano."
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
  private_subnets  = local.es_prod ? [for i in range(var.cantidad_zonas) : cidrsubnet(var.vpc_cidr, 4, i + 4)] : []
  database_subnets = local.subredes_datos

  create_database_subnet_group       = var.crear_subred_datos
  database_subnet_group_name         = "${local.prefijo}-db-subnets"
  create_database_subnet_route_table = var.crear_subred_datos

  # NAT Gateway condicional: solo activo en produccion (uno solo)
  enable_nat_gateway     = local.es_prod
  single_nat_gateway     = true
  one_nat_gateway_per_az = false

  enable_dns_hostnames = true
  enable_dns_support   = true
  map_public_ip_on_launch = true

  tags = local.tags_comunes
}

# ------------------------------------------------------------------------------
# Security Groups: ALB Sitio Web y ALB Backends API
# ------------------------------------------------------------------------------
resource "aws_security_group" "alb_web" {
  name        = "${local.prefijo}-alb-web-sg"
  description = "Trafico HTTP publico hacia ALB de Sitio Web"
  vpc_id      = module.vpc.vpc_id

  dynamic "ingress" {
    for_each = toset(var.puertos_publicos)
    content {
      description = "Acceso HTTP publico puerto ${ingress.value}"
      from_port   = ingress.value
      to_port     = ingress.value
      protocol    = "tcp"
      cidr_blocks = ["0.0.0.0/0"]
    }
  }

  egress {
    description = "Trafico de salida sin restricciones"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = local.tags_comunes
}

resource "aws_security_group" "alb_api" {
  name        = "${local.prefijo}-alb-api-sg"
  description = "Trafico HTTP publico hacia ALB de Backends API"
  vpc_id      = module.vpc.vpc_id

  dynamic "ingress" {
    for_each = toset(var.puertos_publicos)
    content {
      description = "Acceso HTTP publico puerto ${ingress.value}"
      from_port   = ingress.value
      to_port     = ingress.value
      protocol    = "tcp"
      cidr_blocks = ["0.0.0.0/0"]
    }
  }

  egress {
    description = "Trafico de salida sin restricciones"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = local.tags_comunes
}

# ------------------------------------------------------------------------------
# Security Groups: Instancias EC2 (Web y Backends API)
# ------------------------------------------------------------------------------
resource "aws_security_group" "ec2_web" {
  name        = "${local.prefijo}-ec2-web-sg"
  description = "HTTP desde ALB Web y SSH administrativo condicional"
  vpc_id      = module.vpc.vpc_id

  ingress {
    description     = "HTTP exclusivamente desde el ALB Web"
    from_port       = 80
    to_port         = 80
    protocol        = "tcp"
    security_groups = [aws_security_group.alb_web.id]
  }

  # Regla de administración (puerto 22) filtrada condicionalmente con for ... if
  # Solo se genera si la regla contiene el ambiente actual (solo dev)
  dynamic "ingress" {
    for_each = [
      for r in local.reglas_seguridad : r
      if contains(r.ambientes, var.environment) && r.puerto == 22
    ]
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

  tags = local.tags_comunes
}

resource "aws_security_group" "ec2_api" {
  name        = "${local.prefijo}-ec2-api-sg"
  description = "HTTP desde ALB API y SSH administrativo condicional"
  vpc_id      = module.vpc.vpc_id

  ingress {
    description     = "HTTP exclusivamente desde el ALB API"
    from_port       = 80
    to_port         = 80
    protocol        = "tcp"
    security_groups = [aws_security_group.alb_api.id]
  }

  # Regla de administración (puerto 22) filtrada condicionalmente con for ... if
  dynamic "ingress" {
    for_each = [
      for r in local.reglas_seguridad : r
      if contains(r.ambientes, var.environment) && r.puerto == 22
    ]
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

  tags = local.tags_comunes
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
    description     = "MySQL desde servidores backend API"
    from_port       = 3306
    to_port         = 3306
    protocol        = "tcp"
    security_groups = [aws_security_group.ec2_api.id, aws_security_group.ec2_web.id]
  }

  egress {
    description = "Salida de base de datos"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = local.tags_comunes
}
