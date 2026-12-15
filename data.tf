# ==============================================================================
# DATA SOURCES - EVALUACIÓN PARCIAL N° 3 (AUY1103)
# ==============================================================================

# Zonas de disponibilidad activas en la región (filtrando zonas compatibles con t3)
data "aws_availability_zones" "available" {
  state = "available"
  filter {
    name   = "opt-in-status"
    values = ["opt-in-not-required"]
  }
}

# Validación de soporte de tipo de instancia (us-east-1e no soporta t3)
data "aws_ec2_instance_type_offerings" "t3" {
  location_type = "availability-zone"
  filter {
    name   = "instance-type"
    values = ["t3.micro", "t3.small"]
  }
}

# Imagen AMI oficial más reciente de Amazon Linux 2023
data "aws_ami" "al2023" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-x86_64"]
  }

  lifecycle {
    postcondition {
      condition     = self.architecture == "x86_64"
      error_message = "Postcondition fallida: La imagen AMI seleccionada debe ser estrictamente de arquitectura x86_64."
    }
  }
}

# Obtención de la IP pública del estudiante para regla administrativa condicional
data "http" "ip_estudiante" {
  url = "https://checkip.amazonaws.com"
}
