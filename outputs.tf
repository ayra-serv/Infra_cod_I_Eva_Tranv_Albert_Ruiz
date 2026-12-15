# ==============================================================================
# OUTPUTS - EVALUACIÓN PARCIAL N° 3 (AUY1103)
# ==============================================================================

output "url_alb_web" {
  description = "URL pública del balanceador para el sitio estático"
  value       = "http://${aws_lb.web.dns_name}"
}

output "url_alb_api" {
  description = "URL pública del balanceador para la API Docker de backends"
  value       = "http://${aws_lb.api.dns_name}"
}

output "instancia_estatica_id" {
  description = "ID de la instancia EC2 estática"
  value       = module.servidor_estatico.ids[0]
}

output "instancias_backend_ids" {
  description = "Lista de IDs de las instancias backend aprovisionadas"
  value       = module.servidores_backend.ids
}

output "subredes_publicas" {
  description = "Subredes públicas calculadas y desplegadas en la VPC"
  value       = local.subredes_publicas
}

output "subredes_datos" {
  description = "Subredes de base de datos calculadas condicionalmente"
  value       = local.subredes_datos
}

output "vpc_netmask" {
  description = "Máscara de red de la VPC calculada con cidrnetmask()"
  value       = cidrnetmask(var.vpc_cidr)
}

output "nat_gateway_estado" {
  description = "Estado e IP del NAT Gateway adaptado condicionalmente por ambiente"
  value = local.es_prod ? (
    length(module.vpc.nat_public_ips) > 0 ? module.vpc.nat_public_ips[0] : "NAT en aprovisionamiento"
  ) : "NAT deshabilitado en dev/qa (ahorro de presupuesto Learner Lab)"
}

output "bd_endpoint" {
  description = "Punto de enlace (endpoint) de la base de datos MySQL (seguro con try)"
  value       = try(aws_db_instance.this[0].address, "Base de datos deshabilitada")
}

output "bd_snapshot_final" {
  description = "Nombre proyectado para el snapshot final al destruir la base de datos"
  value       = try(aws_db_instance.this[0].final_snapshot_identifier, "Sin snapshot")
}

output "bd_password" {
  description = "Contraseña maestra autogenerada de la base de datos"
  value       = random_password.db.result
  sensitive   = true
}

output "resumen_ambiente" {
  description = "Resumen consolidado formateado del ambiente desplegado"
  value = format(
    "%s | %d servidores backend (%s) | BD: %s | proteccion_borrado: %t",
    upper(var.environment),
    local.backends_count,
    local.tipo_instancia,
    var.crear_subred_datos ? "MySQL 8.0" : "no",
    local.rds_deletion_protection
  )
}
