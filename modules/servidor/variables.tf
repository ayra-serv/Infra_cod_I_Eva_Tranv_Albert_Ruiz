variable "nombre" {
  description = "Nombre base para las instancias"
  type        = string
}

variable "cantidad" {
  description = "Cantidad de instancias a desplegar"
  type        = number
  default     = 1
}

variable "tipo_instancia" {
  description = "Tipo de instancia EC2"
  type        = string
  default     = "t3.micro"
}

variable "ami_id" {
  description = "ID de la AMI a utilizar"
  type        = string
}

variable "subnet_ids" {
  description = "Lista de IDs de subredes donde distribuir las instancias"
  type        = list(string)
}

variable "security_group_ids" {
  description = "Lista de IDs de Security Groups a asociar"
  type        = list(string)
}

variable "user_data" {
  description = "Script user_data de aprovisionamiento"
  type        = string
  default     = null
}

variable "instance_profile" {
  description = "Nombre del IAM Instance Profile (si aplica)"
  type        = string
  default     = null
}

variable "tags" {
  description = "Etiquetas adicionales para las instancias"
  type        = map(string)
  default     = {}
}
