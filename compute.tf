# ==============================================================================
# CÓMPUTO EC2 (MÓDULO LOCAL REUTILIZADO) - EVALUACIÓN PARCIAL N° 3 (AUY1103)
# ==============================================================================

# 1. Servidor Web Estático (1 instancia)
module "servidor_estatico" {
  source = "./modules/servidor"

  nombre         = "${local.prefijo}-web"
  cantidad       = 1
  tipo_instancia = local.tipo_instancia
  ami_id         = data.aws_ami.al2023.id
  subnet_ids     = module.vpc.public_subnets
  security_group_ids = [aws_security_group.ec2_web.id]
  instance_profile   = var.usar_lab_instance_profile ? "LabInstanceProfile" : null

  user_data = templatefile("${path.module}/templates/user_data_estatico.sh.tftpl", {
    entorno             = upper(var.environment)
    empresa_nombre      = title(var.empresa)
    proyecto_nombre     = title(var.proyecto)
    integrantes_nombres = local.integrantes_web
    asignatura          = "AUY1103 - Infraestructura como Codigo I"
  })

  tags = {
    Rol = "SitioEstatico"
    App = "Web"
  }

  depends_on = [terraform_data.guardas_validacion]
}

# 2. Servidores Backend Docker (cantidad parametrizada por ambiente: dev=2, qa=3, prod=4)
module "servidores_backend" {
  source = "./modules/servidor"

  nombre         = "${local.prefijo}-backend"
  cantidad       = local.backends_count
  tipo_instancia = local.tipo_instancia
  ami_id         = data.aws_ami.al2023.id
  subnet_ids     = module.vpc.public_subnets
  security_group_ids = [aws_security_group.ec2_api.id]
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
