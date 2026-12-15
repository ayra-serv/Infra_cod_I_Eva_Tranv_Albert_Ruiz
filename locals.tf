# ==============================================================================
# LOCAL VALUES - EVALUACIÓN PARCIAL N° 3 (AUY1103)
# ==============================================================================

locals {
  # ----------------------------------------------------------------------------
  # Etapa 2: Convención de nombres y cadenas estandarizadas
  # ----------------------------------------------------------------------------
  prefijo_crudo = format("%s-%s-%s", var.empresa, var.proyecto, var.environment)
  prefijo       = lower(replace(trimspace(local.prefijo_crudo), " ", "-"))

  # Acortamiento a un máximo de 32 caracteres para ALB y Target Groups (substr)
  nombre_alb_web = substr(format("%s-web-alb", local.prefijo), 0, 32)
  nombre_alb_api = substr(format("%s-api-alb", local.prefijo), 0, 32)
  nombre_tg_web  = substr(format("%s-web-tg", local.prefijo), 0, 32)
  nombre_tg_api  = substr(format("%s-api-tg", local.prefijo), 0, 32)

  # Tags comunes centralizados con merge(), upper(), title() y join()
  # Nota: En AWS ELB/RDS las etiquetas no admiten comas, por lo que se usa '-' como separador en join()
  tags_comunes = merge(
    {
      Environment   = upper(var.environment)
      Owner         = title(join(" - ", var.integrantes))
      Project       = var.proyecto
      Empresa       = var.empresa
      Asignatura    = "AUY1103"
      GestionadoPor = "Terraform"
      Workspace     = terraform.workspace
    },
    var.tags_extra
  )

  # Formato de nombres de integrantes para la página estática
  integrantes_web = title(join(" y ", var.integrantes))

  # ----------------------------------------------------------------------------
  # Etapa 3: Parametrización condicional por ambiente (Matriz estándar)
  # ----------------------------------------------------------------------------
  es_prod = var.environment == "prod"

  # Mapa de configuración por ambiente
  config = {
    dev = {
      backends_count        = 2
      tipo_instancia        = "t3.micro"
      backup_retention_days = 1
    }
    qa = {
      backends_count        = 3
      tipo_instancia        = "t3.micro"
      backup_retention_days = 3
    }
    prod = {
      backends_count        = 4
      tipo_instancia        = "t3.small"
      backup_retention_days = 7
    }
  }

  # Derivación de valores de la matriz mediante lookup() con valor por defecto
  backends_count        = lookup(local.config[var.environment], "backends_count", 2)
  tipo_instancia        = lookup(local.config[var.environment], "tipo_instancia", "t3.micro")
  backup_retention_days = lookup(local.config[var.environment], "backup_retention_days", 1)

  # ----------------------------------------------------------------------------
  # Red: Cálculo de Zonas y Subredes mediante slice(), sort() y cidrsubnet()
  # ----------------------------------------------------------------------------
  # Zonas filtradas válidas para t3 (evita us-east-1e en us-east-1)
  azs_validas = [
    for az in data.aws_availability_zones.available.names :
    az if contains(data.aws_ec2_instance_type_offerings.t3.locations, az)
  ]

  # Selección exacta de zonas con slice() y sort()
  azs_seleccionadas = slice(sort(local.azs_validas), 0, var.cantidad_zonas)

  # Generación dinámica de subredes públicas derivadas del CIDR de la VPC con cidrsubnet()
  subredes_publicas = [
    for i in range(var.cantidad_zonas) :
    cidrsubnet(var.vpc_cidr, 4, i)
  ]

  # Subredes de datos generadas sólo si var.crear_subred_datos es true
  subredes_datos = var.crear_subred_datos ? [
    for i in range(var.cantidad_zonas) :
    cidrsubnet(var.vpc_cidr, 4, i + 8)
  ] : []

  # ----------------------------------------------------------------------------
  # Reglas de Seguridad y Administración Condicional (dynamic for ... if)
  # ----------------------------------------------------------------------------
  cidr_estudiante = try(format("%s/32", chomp(data.http.ip_estudiante.response_body)), "0.0.0.0/0")

  reglas_seguridad = [
    {
      descripcion = "Acceso HTTP publico"
      puerto      = 80
      protocolo   = "tcp"
      cidr_blocks = ["0.0.0.0/0"]
      ambientes   = ["dev", "qa", "prod"]
    },
    {
      descripcion = "Administracion SSH desde IP del estudiante"
      puerto      = 22
      protocolo   = "tcp"
      cidr_blocks = [local.cidr_estudiante]
      ambientes   = ["dev"] # Solo dev
    }
  ]

  # ----------------------------------------------------------------------------
  # Parámetros condicionales de persistencia y protección de Base de Datos
  # ----------------------------------------------------------------------------
  # Multi-AZ y Deletion Protection únicamente en producción (operadores ternarios)
  rds_multi_az            = local.es_prod ? true : false
  rds_deletion_protection = local.es_prod ? true : false

  # Condición compuesta (||, !) para skip_final_snapshot
  # En dev depende de var.conservar_datos; en qa y prod siempre se crea snapshot
  rds_skip_final_snapshot = !(local.es_prod || var.environment == "qa" || var.conservar_datos)
}
