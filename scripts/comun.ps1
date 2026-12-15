# ==============================================================================
# Funciones comunes de los scripts (se cargan con: . "$PSScriptRoot\comun.ps1")
# Compatible con Windows PowerShell 5.1 y PowerShell 7.
# ==============================================================================

# 'Continue': en Windows PowerShell 5.1 con 'Stop', cualquier texto en stderr de un
# ejecutable (aws, terraform) detiene el script. Los errores se controlan con $LASTEXITCODE.
$ErrorActionPreference = 'Continue'
$Global:RaizProyecto = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
Set-Location $Global:RaizProyecto

$Global:AmbientesValidos = @('dev', 'qa', 'staging', 'prod')
$Global:LimiteEc2PorRegion = 9   # Learner Lab: maximo 9 EC2 corriendo por region

function Write-Paso {
    param([string]$Texto)
    Write-Host ''
    Write-Host ('=' * 78) -ForegroundColor Cyan
    Write-Host "  $Texto" -ForegroundColor Cyan
    Write-Host ('=' * 78) -ForegroundColor Cyan
}

function Write-Ok    { param([string]$Texto) Write-Host "[OK]    $Texto" -ForegroundColor Green }
function Write-Aviso { param([string]$Texto) Write-Host "[AVISO] $Texto" -ForegroundColor Yellow }
function Write-Falla { param([string]$Texto) Write-Host "[ERROR] $Texto" -ForegroundColor Red }

function Test-Ambiente {
    param([string]$Ambiente)
    if ($Global:AmbientesValidos -notcontains $Ambiente) {
        throw "Ambiente '$Ambiente' no valido. Use: $($Global:AmbientesValidos -join ', ')"
    }
    if (-not (Test-Path "env\$Ambiente.tfvars")) {
        throw "No existe el archivo env\$Ambiente.tfvars"
    }
}

# Lee un valor simple (string o numero) desde env\<ambiente>.tfvars
function Get-ValorTfvars {
    param([string]$Ambiente, [string]$Clave)
    $linea = Select-String -Path "env\$Ambiente.tfvars" -Pattern "^\s*$Clave\s*=\s*""?([^""#]+)""?" | Select-Object -First 1
    if (-not $linea) { return $null }
    return $linea.Matches[0].Groups[1].Value.Trim()
}

function Get-RegionAmbiente {
    param([string]$Ambiente)
    $region = Get-ValorTfvars -Ambiente $Ambiente -Clave 'region'
    if (-not $region) { $region = 'us-east-1' }
    return $region
}

# Carpeta de evidencias (ignorada por git: puede contener ARNs e IDs de la cuenta)
function Get-RutaEvidencia {
    param([string]$Ambiente, [string]$Paso)
    $dir = Join-Path $Global:RaizProyecto 'evidencias'
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir | Out-Null }
    $marca = Get-Date -Format 'yyyyMMdd-HHmmss'
    return (Join-Path $dir "$marca`_$Ambiente`_$Paso.txt")
}

# Ejecuta terraform; si se indica Log, guarda la salida completa (stdout+stderr) como evidencia
function Invoke-Terraform {
    param(
        [Parameter(Mandatory = $true)][string]$Argumentos,
        [string]$Log,
        [int[]]$CodigosValidos = @(0)
    )
    Write-Host "> terraform $Argumentos" -ForegroundColor DarkGray
    # Out-Host: la salida se muestra en pantalla y no se mezcla con el valor de retorno
    if ($Log) {
        cmd /c "terraform $Argumentos 2>&1" | Tee-Object -FilePath $Log -Append | Out-Host
    } else {
        cmd /c "terraform $Argumentos 2>&1" | Out-Host
    }
    $codigo = $LASTEXITCODE
    if ($CodigosValidos -notcontains $codigo) {
        throw "terraform $Argumentos termino con codigo $codigo"
    }
    return $codigo
}

function Confirm-Accion {
    param([string]$Pregunta)
    $respuesta = Read-Host "$Pregunta Escriba 'si' para continuar"
    return ($respuesta -eq 'si')
}

# Inicializa el backend S3 y selecciona (o crea) el workspace del ambiente
function Initialize-Backend {
    param([string]$Ambiente)
    if (-not (Test-Path 'backend.hcl')) {
        throw "Falta backend.hcl. Ejecute primero: .\scripts\01-backend.ps1"
    }
    Invoke-Terraform -Argumentos 'init -backend-config=backend.hcl -reconfigure -input=false -no-color' | Out-Null
    Invoke-Terraform -Argumentos "workspace select -or-create $Ambiente" | Out-Null
    Write-Ok "Backend S3 inicializado y workspace '$Ambiente' seleccionado"
}

# Cuenta instancias EC2 pending/running en una region (opcionalmente solo las del ambiente)
function Get-CantidadEc2 {
    param([string]$Region, [string]$Ambiente)
    $filtros = @('Name=instance-state-name,Values=pending,running')
    if ($Ambiente) {
        $filtros += "Name=tag:Environment,Values=$($Ambiente.ToUpper())"
        $filtros += 'Name=tag:GestionadoPor,Values=Terraform'
    }
    $n = aws ec2 describe-instances --region $Region --filters $filtros --query 'length(Reservations[].Instances[])' --output text
    if ($LASTEXITCODE -ne 0) { throw 'No se pudo consultar EC2 (revise credenciales del lab)' }
    return [int]$n
}
