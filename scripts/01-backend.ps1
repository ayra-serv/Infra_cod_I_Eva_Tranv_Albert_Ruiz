# ==============================================================================
# 01 - Prepara el backend remoto S3 (una sola vez por cuenta AWS)
# ------------------------------------------------------------------------------
# El bucket se crea con AWS CLI (bootstrap fuera de Terraform) porque:
#   1. El backend no puede administrar el bucket que lo contiene (huevo/gallina).
#   2. En el Learner Lab una SCP niega s3:GetBucketObjectLockConfiguration, y el
#      provider AWS 6.x lee ese dato al crear cualquier aws_s3_bucket, por lo que
#      el recurso falla con AccessDenied (ver INFORME.md, incidencia 8).
# Si backend.hcl ya existe y su bucket existe, solo asegura la configuracion.
# Uso: .\scripts\01-backend.ps1 [-AutoAprobar]
# ==============================================================================
param([switch]$AutoAprobar)
. "$PSScriptRoot\comun.ps1"

$regionBucket = 'us-east-1'

function Set-ConfiguracionBucket {
    param([string]$Bucket)
    aws s3api put-bucket-versioning --bucket $Bucket --region $regionBucket --versioning-configuration Status=Enabled
    aws s3api put-bucket-encryption --bucket $Bucket --region $regionBucket `
        --server-side-encryption-configuration 'Rules=[{ApplyServerSideEncryptionByDefault={SSEAlgorithm=AES256}}]'
    aws s3api put-public-access-block --bucket $Bucket --region $regionBucket `
        --public-access-block-configuration 'BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true'
    aws s3api put-bucket-tagging --bucket $Bucket --region $regionBucket `
        --tagging 'TagSet=[{Key=Asignatura,Value=AUY1103},{Key=Proposito,Value=TerraformState},{Key=GestionadoPor,Value=Bootstrap-CLI}]'
    if ($LASTEXITCODE -ne 0) { throw "No se pudo configurar el bucket $Bucket" }
    Write-Ok 'Versionado, cifrado AES256, bloqueo publico y tags aplicados'
}

function Write-BackendHcl {
    param([string]$Bucket)
    $contenido = @"
# Configuracion parcial del backend S3 (generada por scripts\01-backend.ps1)
# Uso: terraform init -backend-config=backend.hcl
bucket       = "$Bucket"
key          = "plataforma/terraform.tfstate"
region       = "$regionBucket"
encrypt      = true
use_lockfile = true
"@
    [System.IO.File]::WriteAllText((Join-Path $Global:RaizProyecto 'backend.hcl'), $contenido, (New-Object System.Text.ASCIIEncoding))
    Write-Ok 'backend.hcl generado (haga commit para reutilizarlo al clonar)'
}

Write-Paso 'Backend remoto S3 para el estado de Terraform'

if (Test-Path 'backend.hcl') {
    $bucket = (Select-String -Path 'backend.hcl' -Pattern '^\s*bucket\s*=\s*"([^"]+)"').Matches[0].Groups[1].Value
    aws s3api head-bucket --bucket $bucket --region $regionBucket 2>$null | Out-Null
    if ($LASTEXITCODE -eq 0) {
        Write-Ok "El bucket de estado ya existe: $bucket ($regionBucket)"
        Set-ConfiguracionBucket $bucket
        return
    }
    Write-Aviso "backend.hcl apunta a '$bucket' pero el bucket no existe en esta cuenta (lab nuevo o reseteado). Se creara uno nuevo."
}

if (-not $AutoAprobar) {
    if (-not (Confirm-Accion 'Se creara un bucket S3 (versionado, cifrado y privado) para el estado.')) {
        throw 'Operacion cancelada por el usuario'
    }
}

# Sufijo aleatorio: nombre global unico sin exponer el Account ID
$sufijo = -join ((1..8) | ForEach-Object { '{0:x}' -f (Get-Random -Maximum 16) })
$bucket = "auy1103-tfstate-$sufijo"
aws s3api create-bucket --bucket $bucket --region $regionBucket | Out-Null
if ($LASTEXITCODE -ne 0) { throw "No se pudo crear el bucket $bucket" }
Write-Ok "Bucket creado: $bucket ($regionBucket)"

Set-ConfiguracionBucket $bucket
Write-BackendHcl $bucket
