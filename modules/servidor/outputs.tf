output "ids" {
  description = "IDs de las instancias EC2 creadas"
  value       = aws_instance.this[*].id
}

output "private_ips" {
  description = "IPs privadas de las instancias EC2 creadas"
  value       = aws_instance.this[*].private_ip
}

output "public_ips" {
  description = "IPs publicas de las instancias EC2 creadas (si tienen)"
  value       = aws_instance.this[*].public_ip
}
