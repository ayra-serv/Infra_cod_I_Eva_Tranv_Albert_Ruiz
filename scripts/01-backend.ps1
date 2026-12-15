# ==============================================================================
# 01 - Prepara el backend remoto S3 (una sola vez por cuenta AWS)
# Si backend.hcl ya existe y su bucket existe, no hace nada.
# Si no, ejecuta bootstrap/ (Terraform) para crear el bucket y genera backend.hcl.
# Uso: .\scripts\01-backend.ps1 [-AutoAprobar]
# ==============================================================================
param([switch]$AutoAprobar)
. "$PSScriptRoot\comun.ps1"

Write-Paso 'Backend remoto S3 para el estado de Terraform'

if (Test-Path 'backend.hcl') {
    $bucket = (Select-String -Path 'backend.hcl' -Pattern '^\s*bucket\s*=\s*"([^"]+)"').Matches[0].Groups[1].Value
    $regionBucket = (Select-String -Path 'backend.hcl' -Pattern '^\s*region\s*=\s*"([^"]+)"').Matches[0].Groups[1].Value
    aws s3api head-bucket --bucket $bucket --region $regionBucket 2>$null | Out-Null
    if ($LASTEXITCODE -eq 0) {
        Write-Ok "El bucket de estado ya existe: $bucket ($regionBucket). No se requiere bootstrap."
        return
    }
    Write-Aviso "backend.hcl apunta a '$bucket' pero el bucket no existe en esta cuenta (lab nuevo o reseteado). Se creara uno nuevo."
}

if (-not $AutoAprobar) {
    if (-not (Confirm-Accion 'Se creara un bucket S3 (versionado, cifrado y privado) para el estado.')) {
        throw 'Operacion cancelada por el usuario'
    }
}

Invoke-Terraform -Argumentos '-chdir=bootstrap init -input=false -no-color' | Out-Null
Invoke-Terraform -Argumentos '-chdir=bootstrap apply -input=false -auto-approve -no-color' | Out-Null

$bucket = (terraform -chdir=bootstrap output -raw bucket)
$region = (terraform -chdir=bootstrap output -raw region)
if (-not $bucket) { throw 'No se pudo leer el nombre del bucket desde bootstrap' }

$contenido = @"
# Configuracion parcial del backend S3 (generada por scripts\01-backend.ps1)
# Uso: terraform init -backend-config=backend.hcl
bucket       = "$bucket"
key          = "plataforma/terraform.tfstate"
region       = "$region"
encrypt      = true
use_lockfile = true
"@
# ASCII sin BOM para que Terraform lo lea sin problemas
[System.IO.File]::WriteAllText((Join-Path $Global:RaizProyecto 'backend.hcl'), $contenido, (New-Object System.Text.ASCIIEncoding))

Write-Ok "Bucket creado: $bucket ($region)"
Write-Ok 'backend.hcl generado. Haga commit de backend.hcl para reutilizarlo al clonar el repositorio.'
