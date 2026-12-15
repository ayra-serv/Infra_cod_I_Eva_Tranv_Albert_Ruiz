# ==============================================================================
# Levanta un ambiente completo en un solo comando:
#   00 verificar entorno -> 01 backend S3 -> 02 plan + apply -> 03 verificacion
# Uso:
#   .\scripts\levantar.ps1 -Ambiente dev
#   .\scripts\levantar.ps1 -Ambiente staging -AutoAprobar
# ==============================================================================
param(
    [Parameter(Mandatory = $true)][ValidateSet('dev', 'qa', 'staging', 'prod')][string]$Ambiente,
    [switch]$AutoAprobar
)
$ErrorActionPreference = 'Stop'

& "$PSScriptRoot\00-verificar-entorno.ps1"
& "$PSScriptRoot\01-backend.ps1" -AutoAprobar:$AutoAprobar
& "$PSScriptRoot\02-desplegar.ps1" -Ambiente $Ambiente -AutoAprobar:$AutoAprobar
& "$PSScriptRoot\03-verificar.ps1" -Ambiente $Ambiente
