# ==============================================================================
# AMBIENTE PROD - us-west-2 (produccion: alta disponibilidad y proteccion)
# ==============================================================================
environment = "prod"
region      = "us-west-2"
empresa     = "duoc"
proyecto    = "plataforma"
integrantes = ["albert ruiz"]

# Tamanos de instancia (Item II): prod no admite micro/nano (precondition)
tipos_instancia = {
  web        = "t3.small"
  backend    = "t3.small"
  base_datos = "db.t3.small"
}
cantidad_backends = 4

# Red
vpc_cidr       = "10.20.0.0/16"
cantidad_zonas = 3

# Politicas de seguridad (Item II): HTTP + HTTPS (443 preparado para certificado ACM), sin SSH
reglas_ingreso_publico = [
  { descripcion = "HTTP publico", puerto = 80, cidr_blocks = ["0.0.0.0/0"] },
  { descripcion = "HTTPS publico", puerto = 443, cidr_blocks = ["0.0.0.0/0"] }
]
habilitar_ssh_admin = false

# Base de datos
crear_subred_datos     = true
retencion_backups_dias = 7
conservar_datos        = true
snapshot_restauracion  = null

# Item I paso 5: cambiar a true para incorporar Secrets Manager + SSM + alarma CloudWatch
incorporar_objetos_nuevos = false

tags_extra = { Evaluacion = "EFT", CentroCosto = "Produccion", Criticidad = "Alta" }
