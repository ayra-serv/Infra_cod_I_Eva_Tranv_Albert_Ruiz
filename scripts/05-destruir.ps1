# ==============================================================================
# 05 - Destruye un ambiente (cierre del ciclo de vida y cuidado del presupuesto)
# En prod, RDS tiene deletion_protection: primero se levanta de forma controlada
# (apply con forzar_desproteccion=true) y luego se destruye.
# Uso: .\scripts\05-destruir.ps1 -Ambiente dev [-AutoAprobar]
# ==============================================================================
param(
    [Parameter(Mandatory = $true)][ValidateSet('dev', 'qa', 'staging', 'prod')][string]$Ambiente,
    [switch]$AutoAprobar
)
. "$PSScriptRoot\comun.ps1"
Test-Ambiente $Ambiente
$region = Get-RegionAmbiente $Ambiente
$varFile = "-var-file=env/$Ambiente.tfvars"
$log = Get-RutaEvidencia $Ambiente 'destroy'

Initialize-Backend $Ambiente

if (-not $AutoAprobar) {
    if (-not (Confirm-Accion "Se DESTRUIRAN todos los recursos del ambiente '$Ambiente' ($region).")) {
        throw 'Destroy cancelado por el usuario'
    }
}

$extra = ''
if ($Ambiente -eq 'prod') {
    Write-Paso '1/2 Prod: levantando deletion_protection de RDS de forma controlada'
    $extra = '-var=forzar_desproteccion=true'
    Invoke-Terraform -Argumentos "apply $varFile $extra -input=false -no-color -auto-approve" -Log $log | Out-Null
}

Write-Paso "Destroy del ambiente '$Ambiente'"
Invoke-Terraform -Argumentos "destroy $varFile $extra -input=false -no-color -auto-approve" -Log $log | Out-Null

$restantes = Get-CantidadEc2 -Region $region -Ambiente $Ambiente
Write-Ok "Ambiente '$Ambiente' destruido. EC2 restantes del ambiente: $restantes"
if ((Get-ValorTfvars -Ambiente $Ambiente -Clave 'conservar_datos') -eq 'true') {
    Write-Aviso 'conservar_datos = true: quedo un snapshot final de RDS (ver consola RDS > Snapshots).'
}
Write-Ok "Evidencia: $log"
