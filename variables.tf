# ==============================================================================
# VARIABLES DE ENTRADA - EVALUACIÓN FINAL TRANSVERSAL (AUY1103)
# ==============================================================================

# ------------------------------------------------------------------------------
# Identidad del despliegue
# ------------------------------------------------------------------------------
variable "environment" {
  description = "Ambiente de despliegue de la infraestructura (dev, qa, staging, prod)"
  type        = string
  default     = "dev"

  validation {
    condition     = contains(["dev", "qa", "staging", "prod"], var.environment)
    error_message = "El valor del ambiente debe ser estrictamente 'dev', 'qa', 'staging' o 'prod'."
  }
}

variable "empresa" {
  description = "Identificador corto de la empresa (minúsculas, números y guiones)"
  type        = string
  default     = "duoc"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{2,15}$", var.empresa))
    error_message = "La empresa debe contener entre 3 y 16 caracteres alfanuméricos en minúsculas y comenzar con letra."
  }
}

variable "proyecto" {
  description = "Identificador corto del proyecto (minúsculas, números y guiones)"
  type        = string
  default     = "plataforma"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{2,15}$", var.proyecto))
    error_message = "El proyecto debe contener entre 3 y 16 caracteres alfanuméricos en minúsculas y comenzar con letra."
  }
}

variable "integrantes" {
  description = "Lista con los nombres de los responsables del proyecto"
  type        = list(string)
  default     = ["albert ruiz"]
}

variable "tags_extra" {
  description = "Mapa de etiquetas personalizadas adicionales"
  type        = map(string)
  default     = {}
}

# ------------------------------------------------------------------------------
# Ítem II: Región parametrizada
# ------------------------------------------------------------------------------
variable "region" {
  description = "Región de AWS donde se aprovisionarán los recursos del ambiente"
  type        = string
  default     = "us-east-1"

  validation {
    condition     = contains(["us-east-1", "us-west-2"], var.region)
    error_message = "El Learner Lab solo autoriza despliegues en las regiones us-east-1 o us-west-2."
  }
}

# ------------------------------------------------------------------------------
# Ítem II: Tamaños de instancia parametrizados
# ------------------------------------------------------------------------------
variable "tipos_instancia" {
  description = "Tamaños de cómputo por capa: servidor web, backends API y base de datos RDS"
  type = object({
    web        = string
    backend    = string
    base_datos = string
  })
  default = {
    web        = "t3.micro"
    backend    = "t3.micro"
    base_datos = "db.t3.micro"
  }

  # Learner Lab: EC2 admite nano, micro, small, medium y large
  validation {
    condition = alltrue([
      for capa in ["web", "backend"] :
      can(regex("^t[23]\\.(nano|micro|small|medium|large)$", var.tipos_instancia[capa]))
    ])
    error_message = "Los tipos EC2 (web y backend) deben ser familia t2/t3 entre nano y large (límite del Learner Lab)."
  }

  # Learner Lab: RDS admite nano, micro, small y medium (clases burstable)
  validation {
    condition     = can(regex("^db\\.t[34]g?\\.(micro|small|medium)$", var.tipos_instancia.base_datos))
    error_message = "El tipo RDS debe ser burstable db.t3/db.t4g entre micro y medium (límite del Learner Lab)."
  }
}

variable "cantidad_backends" {
  description = "Cantidad de servidores backend API detrás del ALB"
  type        = number
  default     = 2

  # 1 web + backends debe quedar bajo el límite de 9 EC2 por región del Learner Lab
  validation {
    condition     = var.cantidad_backends >= 1 && var.cantidad_backends <= 4
    error_message = "La cantidad de backends debe estar entre 1 y 4 (límite de 9 EC2 por región del Learner Lab)."
  }
}

# ------------------------------------------------------------------------------
# Ítem II: Políticas de seguridad parametrizadas
# ------------------------------------------------------------------------------
variable "reglas_ingreso_publico" {
  description = "Política de seguridad de los balanceadores: puertos y orígenes permitidos desde Internet"
  type = list(object({
    descripcion = string
    puerto      = number
    protocolo   = optional(string, "tcp")
    cidr_blocks = list(string)
  }))
  default = [
    {
      descripcion = "HTTP publico"
      puerto      = 80
      cidr_blocks = ["0.0.0.0/0"]
    }
  ]

  validation {
    condition     = alltrue([for r in var.reglas_ingreso_publico : r.puerto > 0 && r.puerto < 65536])
    error_message = "Cada regla debe usar un puerto entre 1 y 65535."
  }

  validation {
    condition = alltrue(flatten([
      for r in var.reglas_ingreso_publico : [for c in r.cidr_blocks : can(cidrhost(c, 0))]
    ]))
    error_message = "Todos los cidr_blocks de las reglas deben ser CIDR IPv4 válidos (ej. 0.0.0.0/0)."
  }
}

variable "habilitar_ssh_admin" {
  description = "Habilita la regla de administración SSH (puerto 22) en las instancias EC2"
  type        = bool
  default     = false
}

variable "cidrs_admin" {
  description = "Orígenes permitidos para SSH. Vacío = se detecta automáticamente la IP pública de quien ejecuta"
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for c in var.cidrs_admin : can(cidrhost(c, 0))])
    error_message = "Los cidrs_admin deben ser CIDR IPv4 válidos (ej. 200.1.2.3/32)."
  }
}

# ------------------------------------------------------------------------------
# Red
# ------------------------------------------------------------------------------
variable "vpc_cidr" {
  description = "Bloque CIDR asignado a la VPC corporativa"
  type        = string
  default     = "10.0.0.0/16"

  validation {
    condition     = can(cidrhost(var.vpc_cidr, 0))
    error_message = "El bloque vpc_cidr debe corresponder a una notación CIDR válida IPv4 (ej. 10.0.0.0/16)."
  }
}

variable "cantidad_zonas" {
  description = "Cantidad de zonas de disponibilidad a utilizar (entre 2 y 3 para alta disponibilidad)"
  type        = number
  default     = 2

  validation {
    condition     = var.cantidad_zonas >= 2 && var.cantidad_zonas <= 3
    error_message = "La cantidad de zonas de disponibilidad debe ser exactamente 2 o 3."
  }
}

# ------------------------------------------------------------------------------
# Base de datos y persistencia
# ------------------------------------------------------------------------------
variable "crear_subred_datos" {
  description = "Bandera condicional para crear subredes de datos y la base de datos RDS"
  type        = bool
  default     = true
}

variable "retencion_backups_dias" {
  description = "Días de retención de backups automáticos de RDS"
  type        = number
  default     = 1

  validation {
    condition     = var.retencion_backups_dias >= 0 && var.retencion_backups_dias <= 35
    error_message = "La retención de backups de RDS debe estar entre 0 y 35 días."
  }
}

variable "conservar_datos" {
  description = "Genera snapshot final de la base de datos al ejecutar terraform destroy"
  type        = bool
  default     = false
}

variable "snapshot_restauracion" {
  description = "Identificador del snapshot final desde el que se restaurará la base de datos (null para BD nueva)"
  type        = string
  default     = null
}

variable "forzar_desproteccion" {
  description = "Desactiva temporalmente deletion_protection de RDS para poder destruir prod de forma controlada"
  type        = bool
  default     = false
}

# ------------------------------------------------------------------------------
# Ítem I paso 5: Incorporación de nuevos objetos
# ------------------------------------------------------------------------------
variable "incorporar_objetos_nuevos" {
  description = "Agrega los nuevos objetos: secreto de credenciales RDS en Secrets Manager y bucket S3 de la aplicación"
  type        = bool
  default     = false
}

# ------------------------------------------------------------------------------
# Learner Lab
# ------------------------------------------------------------------------------
variable "usar_lab_instance_profile" {
  description = "Asocia el perfil IAM existente 'LabInstanceProfile' del Learner Lab (no se pueden crear roles IAM)"
  type        = bool
  default     = true
}
