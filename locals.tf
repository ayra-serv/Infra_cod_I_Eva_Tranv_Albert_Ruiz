# ==============================================================================
# LOCAL VALUES - EVALUACIÓN FINAL TRANSVERSAL (AUY1103)
# ==============================================================================

locals {
  # ----------------------------------------------------------------------------
  # Convención de nombres y cadenas estandarizadas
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
      Region        = var.region
    },
    var.tags_extra
  )

  # Formato de nombres de responsables para la página estática
  integrantes_web = title(join(" y ", var.integrantes))

  # ----------------------------------------------------------------------------
  # Políticas por ambiente (lo que NO es tamaño ni región, que vienen del tfvars)
  # ----------------------------------------------------------------------------
  politicas_ambiente = {
    dev     = { multi_az = false, proteccion_borrado = false, nat_gateway = false }
    qa      = { multi_az = false, proteccion_borrado = false, nat_gateway = false }
    staging = { multi_az = false, proteccion_borrado = false, nat_gateway = false }
    prod    = { multi_az = true, proteccion_borrado = true, nat_gateway = true }
  }

  # lookup() con valor por defecto seguro (el ambiente más restrictivo sin costo extra)
  politica = lookup(local.politicas_ambiente, var.environment, local.politicas_ambiente["staging"])

  es_prod = var.environment == "prod"

  # Tipos EC2 distintos a validar contra las zonas de disponibilidad (distinct + values)
  tipos_ec2 = distinct([var.tipos_instancia.web, var.tipos_instancia.backend])

  # ----------------------------------------------------------------------------
  # Red: Cálculo de Zonas y Subredes mediante slice(), sort() y cidrsubnet()
  # ----------------------------------------------------------------------------
  # Zonas que ofrecen TODOS los tipos EC2 elegidos (ej. us-east-1e no ofrece t3)
  azs_validas = [
    for az in data.aws_availability_zones.available.names : az
    if alltrue([for tipo, oferta in data.aws_ec2_instance_type_offerings.tipos : contains(oferta.locations, az)])
  ]

  # Selección exacta de zonas con slice() y sort()
  azs_seleccionadas = slice(sort(local.azs_validas), 0, var.cantidad_zonas)

  # Subredes públicas derivadas del CIDR de la VPC con cidrsubnet()
  subredes_publicas = [
    for i in range(var.cantidad_zonas) :
    cidrsubnet(var.vpc_cidr, 4, i)
  ]

  # Subredes privadas solo cuando hay NAT Gateway (prod)
  subredes_privadas = local.politica.nat_gateway ? [
    for i in range(var.cantidad_zonas) :
    cidrsubnet(var.vpc_cidr, 4, i + 4)
  ] : []

  # Subredes de datos generadas sólo si var.crear_subred_datos es true
  subredes_datos = var.crear_subred_datos ? [
    for i in range(var.cantidad_zonas) :
    cidrsubnet(var.vpc_cidr, 4, i + 8)
  ] : []

  # ----------------------------------------------------------------------------
  # Seguridad: regla de administración SSH condicional
  # ----------------------------------------------------------------------------
  cidr_ejecutor = try(format("%s/32", chomp(data.http.ip_ejecutor.response_body)), "0.0.0.0/32")

  # Si no se entregan cidrs_admin se usa la IP pública detectada (coalescelist)
  cidrs_ssh = coalescelist(var.cidrs_admin, [local.cidr_ejecutor])

  reglas_admin = var.habilitar_ssh_admin ? [
    {
      descripcion = "Administracion SSH restringida"
      puerto      = 22
      protocolo   = "tcp"
      cidr_blocks = local.cidrs_ssh
    }
  ] : []

  # ----------------------------------------------------------------------------
  # Parámetros condicionales de persistencia y protección de Base de Datos
  # ----------------------------------------------------------------------------
  # La protección de borrado se puede levantar de forma controlada para destruir prod
  rds_deletion_protection = local.politica.proteccion_borrado && !var.forzar_desproteccion

  # Snapshot final al destruir solo si el ambiente decide conservar datos
  rds_skip_final_snapshot = !var.conservar_datos
}
