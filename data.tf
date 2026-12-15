# ==============================================================================
# DATA SOURCES - EVALUACIÓN FINAL TRANSVERSAL (AUY1103)
# ==============================================================================

# Zonas de disponibilidad activas en la región elegida
data "aws_availability_zones" "available" {
  state = "available"
  filter {
    name   = "opt-in-status"
    values = ["opt-in-not-required"]
  }
}

# Zonas que ofrecen cada tipo de instancia parametrizado (ej. us-east-1e no ofrece t3)
data "aws_ec2_instance_type_offerings" "tipos" {
  for_each      = toset(local.tipos_ec2)
  location_type = "availability-zone"

  filter {
    name   = "instance-type"
    values = [each.value]
  }
}

# Imagen AMI oficial más reciente de Amazon Linux 2023 (se resuelve por región)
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

# IP pública de quien ejecuta Terraform, para la regla SSH administrativa
data "http" "ip_ejecutor" {
  url = "https://checkip.amazonaws.com"
}
