# ==============================================================================
# 00 - Verifica herramientas y credenciales del Learner Lab
# Uso: .\scripts\00-verificar-entorno.ps1
# ==============================================================================
. "$PSScriptRoot\comun.ps1"

Write-Paso 'Verificacion del entorno de trabajo'

$faltan = @()
foreach ($herramienta in @('terraform', 'aws', 'git')) {
    if (Get-Command $herramienta -ErrorAction SilentlyContinue) {
        $version = (& $herramienta --version 2>&1 | Select-Object -First 1)
        Write-Ok "$herramienta -> $version"
    } else {
        Write-Falla "$herramienta no esta instalado o no esta en el PATH"
        $faltan += $herramienta
    }
}
if ($faltan.Count -gt 0) { throw "Faltan herramientas: $($faltan -join ', ')" }

Write-Paso 'Credenciales AWS (AWS Details > AWS CLI del Learner Lab)'
$identidad = aws sts get-caller-identity --query 'Arn' --output text 2>$null
if ($LASTEXITCODE -ne 0 -or -not $identidad) {
    Write-Falla 'Las credenciales no funcionan o expiraron.'
    Write-Host '  1. En el lab: Start Lab > AWS Details > AWS CLI: Show'
    Write-Host '  2. Copie el bloque [default] completo en:'
    Write-Host "     $env:USERPROFILE\.aws\credentials"
    Write-Host '     (comando: notepad $env:USERPROFILE\.aws\credentials)'
    throw 'Credenciales AWS no validas'
}
Write-Ok "Sesion activa: $identidad"
if ($identidad -notmatch 'voclabs|LabRole|vocstartsoft') {
    Write-Aviso 'La identidad no parece ser del Learner Lab. Verifique que esta en la cuenta correcta.'
}

Write-Paso 'Instancias EC2 corriendo por region (limite Learner Lab: 9 por region)'
foreach ($region in @('us-east-1', 'us-west-2')) {
    $n = Get-CantidadEc2 -Region $region
    if ($n -ge $Global:LimiteEc2PorRegion) { Write-Aviso "$region : $n instancias (limite alcanzado)" }
    else { Write-Ok "$region : $n instancias corriendo" }
}

Write-Ok 'Entorno listo'
