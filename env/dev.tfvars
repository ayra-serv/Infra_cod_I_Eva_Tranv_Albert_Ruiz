# ==============================================================================
# AMBIENTE DEV - us-east-1 (desarrollo, costo minimo)
# ==============================================================================
environment = "dev"
region      = "us-east-1"
empresa     = "duoc"
proyecto    = "plataforma"
integrantes = ["albert ruiz"]

# Tamanos de instancia (Item II)
tipos_instancia = {
  web        = "t3.micro"
  backend    = "t3.micro"
  base_datos = "db.t3.micro"
}
cantidad_backends = 2

# Red
vpc_cidr       = "10.0.0.0/16"
cantidad_zonas = 2

# Politicas de seguridad (Item II): HTTP publico + SSH solo desde la IP de quien ejecuta
reglas_ingreso_publico = [
  { descripcion = "HTTP publico", puerto = 80, cidr_blocks = ["0.0.0.0/0"] }
]
habilitar_ssh_admin = true
cidrs_admin         = [] # vacio = IP publica detectada automaticamente

# Base de datos
crear_subred_datos     = true
retencion_backups_dias = 1
conservar_datos        = false
snapshot_restauracion  = null

# Item I paso 5: cambiar a true para incorporar Secrets Manager + SSM + alarma CloudWatch
incorporar_objetos_nuevos = false

tags_extra = { Evaluacion = "EFT", CentroCosto = "Desarrollo" }
