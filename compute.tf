# ==============================================================================
# CÓMPUTO EC2 (MÓDULO LOCAL REUTILIZADO) - EVALUACIÓN FINAL TRANSVERSAL (AUY1103)
# ==============================================================================

# 1. Servidor Web Estático (1 instancia)
module "servidor_estatico" {
  source = "./modules/servidor"

  nombre             = "${local.prefijo}-web"
  cantidad           = 1
  tipo_instancia     = var.tipos_instancia.web
  ami_id             = data.aws_ami.al2023.id
  subnet_ids         = module.vpc.public_subnets
  security_group_ids = [aws_security_group.ec2["web"].id]
  instance_profile   = var.usar_lab_instance_profile ? "LabInstanceProfile" : null

  user_data = templatefile("${path.module}/templates/user_data_estatico.sh.tftpl", {
    entorno             = upper(var.environment)
    empresa_nombre      = title(var.empresa)
    proyecto_nombre     = title(var.proyecto)
    integrantes_nombres = local.integrantes_web
    asignatura          = "AUY1103 - Infraestructura como Codigo I"
    region              = var.region
    tipo_instancia      = var.tipos_instancia.web
  })

  tags = {
    Rol = "SitioEstatico"
    App = "Web"
  }

  depends_on = [terraform_data.guardas_validacion]
}

# 2. Servidores Backend Docker (cantidad y tamaño parametrizados por ambiente en env/<ambiente>.tfvars)
module "servidores_backend" {
  source = "./modules/servidor"

  nombre             = "${local.prefijo}-backend"
  cantidad           = var.cantidad_backends
  tipo_instancia     = var.tipos_instancia.backend
  ami_id             = data.aws_ami.al2023.id
  subnet_ids         = module.vpc.public_subnets
  security_group_ids = [aws_security_group.ec2["api"].id]
  instance_profile   = var.usar_lab_instance_profile ? "LabInstanceProfile" : null

  user_data = templatefile("${path.module}/templates/user_data_backend.sh.tftpl", {
    entorno         = upper(var.environment)
    proyecto_nombre = var.proyecto
  })

  tags = {
    Rol = "BackendDocker"
    App = "API"
  }

  depends_on = [terraform_data.guardas_validacion]
}
