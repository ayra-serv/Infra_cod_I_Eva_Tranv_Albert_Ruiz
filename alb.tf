# ==============================================================================
# APPLICATION LOAD BALANCERS (ALB) - EVALUACIÓN FINAL TRANSVERSAL (AUY1103)
# ==============================================================================

# ------------------------------------------------------------------------------
# 1. ALB Sitio Web Estático (${prefijo}-web)
# ------------------------------------------------------------------------------
resource "aws_lb" "web" {
  name               = local.nombre_alb_web
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb["web"].id]
  subnets            = module.vpc.public_subnets

  enable_deletion_protection = false

  tags = merge(
    local.tags_comunes,
    {
      Name = local.nombre_alb_web
      Rol  = "BalanceadorWeb"
    }
  )
}

resource "aws_lb_target_group" "web" {
  name        = local.nombre_tg_web
  port        = 80
  protocol    = "HTTP"
  vpc_id      = module.vpc.vpc_id
  target_type = "instance"

  deregistration_delay = 10

  health_check {
    path                = "/"
    protocol            = "HTTP"
    matcher             = "200"
    interval            = 15
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 2
  }

  tags = local.tags_comunes
}

resource "aws_lb_listener" "web_http" {
  load_balancer_arn = aws_lb.web.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.web.arn
  }
}

resource "aws_lb_target_group_attachment" "web" {
  target_group_arn = aws_lb_target_group.web.arn
  target_id        = module.servidor_estatico.ids[0]
  port             = 80
}

# ------------------------------------------------------------------------------
# 2. ALB Backends API Docker (${prefijo}-api)
# ------------------------------------------------------------------------------
resource "aws_lb" "api" {
  name               = local.nombre_alb_api
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb["api"].id]
  subnets            = module.vpc.public_subnets

  enable_deletion_protection = false

  tags = merge(
    local.tags_comunes,
    {
      Name = local.nombre_alb_api
      Rol  = "BalanceadorAPI"
    }
  )
}

resource "aws_lb_target_group" "api" {
  name        = local.nombre_tg_api
  port        = 80
  protocol    = "HTTP"
  vpc_id      = module.vpc.vpc_id
  target_type = "instance"

  deregistration_delay = 10

  health_check {
    path                = "/"
    protocol            = "HTTP"
    matcher             = "200"
    interval            = 15
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 2
  }

  tags = local.tags_comunes
}

resource "aws_lb_listener" "api_http" {
  load_balancer_arn = aws_lb.api.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.api.arn
  }
}

# Registro iterativo de todas las instancias backend mediante for_each
resource "aws_lb_target_group_attachment" "api" {
  for_each = {
    for idx, id in module.servidores_backend.ids :
    format("backend-%02d", idx + 1) => id
  }

  target_group_arn = aws_lb_target_group.api.arn
  target_id        = each.value
  port             = 80
}
