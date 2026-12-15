# ==============================================================================
# OUTPUTS - EVALUACIÓN FINAL TRANSVERSAL (AUY1103)
# ==============================================================================

output "ambiente" {
  description = "Ambiente, región y zonas del despliegue"
  value = {
    ambiente = var.environment
    region   = var.region
    zonas    = local.azs_seleccionadas
  }
}

output "url_alb_web" {
  description = "URL pública del balanceador para el sitio estático"
  value       = "http://${aws_lb.web.dns_name}"
}

output "url_alb_api" {
  description = "URL pública del balanceador para la API de backends"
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

output "tipos_instancia" {
  description = "Tamaños de cómputo parametrizados aplicados en este ambiente"
  value       = var.tipos_instancia
}

output "reglas_ingreso_publico" {
  description = "Política de seguridad pública aplicada a los ALB"
  value       = [for r in var.reglas_ingreso_publico : format("%s %s/%d desde %s", r.descripcion, r.protocolo, r.puerto, join(", ", r.cidr_blocks))]
}

output "security_group_ids" {
  description = "IDs de los Security Groups por capa (usados en la demostración de drift)"
  value = merge(
    { for k, sg in aws_security_group.alb : "alb_${k}" => sg.id },
    { for k, sg in aws_security_group.ec2 : "ec2_${k}" => sg.id }
  )
}

output "ssh_admin" {
  description = "Estado de la regla de administración SSH"
  value       = var.habilitar_ssh_admin ? format("Habilitado desde %s", join(", ", local.cidrs_ssh)) : "Deshabilitado"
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
  value = local.politica.nat_gateway ? (
    length(module.vpc.nat_public_ips) > 0 ? module.vpc.nat_public_ips[0] : "NAT en aprovisionamiento"
  ) : "NAT deshabilitado en ${var.environment} (ahorro de presupuesto Learner Lab)"
}

output "bd_endpoint" {
  description = "Punto de enlace (endpoint) de la base de datos MySQL (seguro con try)"
  value       = try(aws_db_instance.this[0].address, "Base de datos deshabilitada")
}

output "bd_snapshot_final" {
  description = "Snapshot final que se creará al destruir (si conservar_datos = true)"
  value       = var.conservar_datos ? try(aws_db_instance.this[0].final_snapshot_identifier, "Sin base de datos") : "No se conserva snapshot en este ambiente"
}

output "bd_password" {
  description = "Contraseña maestra autogenerada de la base de datos"
  value       = random_password.db.result
  sensitive   = true
}

output "objetos_nuevos" {
  description = "Objetos incorporados en el paso 5 del Ítem I"
  value = var.incorporar_objetos_nuevos ? {
    secreto_bd = try(aws_secretsmanager_secret.bd[0].name, "sin base de datos")
    manifiesto = aws_ssm_parameter.manifiesto[0].name
    alarma     = aws_cloudwatch_metric_alarm.backends_no_saludables[0].alarm_name
    topico_sns = aws_sns_topic.alertas[0].name
  } : null
}

output "resumen_ambiente" {
  description = "Resumen consolidado formateado del ambiente desplegado"
  value = format(
    "%s | %s | web %s + %d backend %s | BD: %s %s | multi_az: %t | proteccion_borrado: %t",
    upper(var.environment),
    var.region,
    var.tipos_instancia.web,
    var.cantidad_backends,
    var.tipos_instancia.backend,
    var.crear_subred_datos ? "MySQL 8.0" : "no",
    var.tipos_instancia.base_datos,
    local.politica.multi_az,
    local.rds_deletion_protection
  )
}
