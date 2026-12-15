resource "aws_instance" "this" {
  count = var.cantidad

  ami                         = var.ami_id
  instance_type               = var.tipo_instancia
  subnet_id                   = element(var.subnet_ids, count.index)
  associate_public_ip_address = true
  vpc_security_group_ids      = var.security_group_ids
  iam_instance_profile        = var.instance_profile
  user_data                   = var.user_data
  user_data_replace_on_change = true

  metadata_options {
    http_tokens                 = "required" # IMDSv2
    http_put_response_hop_limit = 2
    http_endpoint               = "enabled"
  }

  tags = merge(
    var.tags,
    {
      Name = format("%s-%02d", var.nombre, count.index + 1)
    }
  )
}
