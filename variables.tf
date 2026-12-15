# ==============================================================================
# VARIABLES DE ENTRADA - EVALUACIÓN PARCIAL N° 3 (AUY1103)
# ==============================================================================

variable "environment" {
  description = "Ambiente de despliegue de la infraestructura (dev, qa, prod)"
  type        = string
  default     = "dev"

  validation {
    condition     = contains(["dev", "qa", "prod"], var.environment)
    error_message = "El valor del ambiente debe ser estrictamente 'dev', 'qa' o 'prod'."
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
  description = "Lista con los nombres de los integrantes del equipo evaluado"
  type        = list(string)
  default     = ["abraham ravelo", "albert ruiz"]
}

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

variable "crear_subred_datos" {
  description = "Bandera condicional para crear o no subredes privadas dedicadas para bases de datos"
  type        = bool
  default     = true
}

variable "conservar_datos" {
  description = "Bandera para generar snapshot final en dev al ejecutar terraform destroy"
  type        = bool
  default     = false
}

variable "snapshot_restauracion" {
  description = "Identificador del snapshot final desde el que se restaurará la base de datos (null para BD nueva)"
  type        = string
  default     = null
}

variable "region" {
  description = "Región de AWS donde se aprovisionarán los recursos"
  type        = string
  default     = "us-east-1"

  validation {
    condition     = contains(["us-east-1", "us-west-2"], var.region)
    error_message = "El Learner Lab solo autoriza despliegues en las regiones us-east-1 o us-west-2."
  }
}

variable "tipo_instancia" {
  description = "Tipo de instancia por defecto en EC2"
  type        = string
  default     = "t3.micro"

  validation {
    condition     = can(regex("^t[23]\\.(nano|micro|small|medium)$", var.tipo_instancia))
    error_message = "Tipo de instancia no permitido. Debe ser de familia t2/t3 y hasta tamaño medium."
  }
}

variable "puertos_publicos" {
  description = "Lista de puertos TCP públicos habilitados en los balanceadores de carga"
  type        = list(number)
  default     = [80]
}

variable "usar_lab_instance_profile" {
  description = "Asocia el perfil IAM existente 'LabInstanceProfile' del Learner Lab"
  type        = bool
  default     = true
}

variable "tags_extra" {
  description = "Mapa de etiquetas personalizadas adicionales"
  type        = map(string)
  default     = {}
}
