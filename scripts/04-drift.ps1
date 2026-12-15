# ==============================================================================
# 04 - Demostracion de deteccion y correccion de drift (IE2.3.2)
#   1. Plan base sin cambios
#   2. Cambio manual "fuera de Terraform" (simula un operador en la consola):
#        - abre el puerto 3389 a Internet en el SG de la instancia web
#        - modifica el tag Environment de la instancia web
#   3. terraform plan -refresh-only  -> detecta la discrepancia con el estado
#   4. terraform plan                -> muestra como se revierte
#   5. terraform apply               -> corrige y vuelve al estado declarado
#   6. Plan final sin cambios        -> infraestructura consistente
# Uso: .\scripts\04-drift.ps1 -Ambiente dev
# ==============================================================================
param(
    [Parameter(Mandatory = $true)][ValidateSet('dev', 'qa', 'staging', 'prod')][string]$Ambiente,
    [switch]$SinPausas
)
. "$PSScriptRoot\comun.ps1"
Test-Ambiente $Ambiente
$region = Get-RegionAmbiente $Ambiente
$varFile = "-var-file=env/$Ambiente.tfvars"
$log = Get-RutaEvidencia $Ambiente 'drift'

function Wait-Explicacion {
    if ($SinPausas) { Start-Sleep -Seconds 2; return }
    Read-Host '  [Enter] para continuar' | Out-Null
}

Initialize-Backend $Ambiente

Write-Paso '1/6 Plan base: la infraestructura coincide con el codigo'
$c = Invoke-Terraform -Argumentos "plan $varFile -input=false -no-color -detailed-exitcode" -Log $log -CodigosValidos @(0, 2)
if ($c -eq 0) { Write-Ok 'Sin cambios pendientes (codigo de salida 0)' } else { Write-Aviso 'Ya existian cambios pendientes antes de la demostracion' }
Wait-Explicacion

Write-Paso '2/6 Cambio manual fuera de Terraform (drift simulado)'
$instancia = terraform output -raw instancia_estatica_id
$sgWeb = (terraform output -json security_group_ids | ConvertFrom-Json).ec2_web
aws ec2 authorize-security-group-ingress --region $region --group-id $sgWeb --protocol tcp --port 3389 --cidr 0.0.0.0/0 | Out-Null
aws ec2 create-tags --region $region --resources $instancia --tags Key=Environment,Value=MODIFICADO-MANUAL Key=DriftDemo,Value=true
Write-Aviso "SG $sgWeb : se abrio RDP 3389 a 0.0.0.0/0 (violacion de la politica de seguridad)"
Write-Aviso "EC2 $instancia : tag Environment cambiado y tag DriftDemo agregado"
Wait-Explicacion

Write-Paso '3/6 Deteccion: terraform plan -refresh-only'
Invoke-Terraform -Argumentos "plan $varFile -refresh-only -input=false -no-color" -Log $log | Out-Null
Wait-Explicacion

Write-Paso '4/6 Plan de correccion: Terraform revierte a lo declarado'
$c = Invoke-Terraform -Argumentos "plan $varFile -input=false -no-color -detailed-exitcode" -Log $log -CodigosValidos @(0, 2)
if ($c -eq 2) { Write-Ok 'Discrepancias detectadas (codigo de salida 2)' }
Wait-Explicacion

Write-Paso '5/6 Correccion: terraform apply'
Invoke-Terraform -Argumentos "apply $varFile -input=false -no-color -auto-approve" -Log $log | Out-Null

Write-Paso '6/6 Verificacion final: sin discrepancias'
$c = Invoke-Terraform -Argumentos "plan $varFile -input=false -no-color -detailed-exitcode" -Log $log -CodigosValidos @(0, 2)
if ($c -eq 0) { Write-Ok 'Infraestructura nuevamente consistente con el codigo y el estado remoto' }
else { Write-Aviso 'Aun quedan cambios pendientes: revise la salida' }
Write-Ok "Evidencia completa en $log"
