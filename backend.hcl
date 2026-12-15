# Configuracion parcial del backend S3 (generada por scripts\01-backend.ps1)
# Uso: terraform init -backend-config=backend.hcl
bucket       = "auy1103-tfstate-eaa3ed8e"
key          = "plataforma/terraform.tfstate"
region       = "us-east-1"
encrypt      = true
use_lockfile = true
