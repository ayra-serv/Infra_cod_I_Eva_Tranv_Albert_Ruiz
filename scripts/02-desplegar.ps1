# ==============================================================================
# 02 - Despliega (o solo planifica) un ambiente
#   init (backend S3) -> workspace -> fmt -> validate -> plan -> apply
# Uso:
#   .\scripts\02-desplegar.ps1 -Ambiente dev
#   .\scripts\02-desplegar.ps1 -Ambiente prod -SoloPlan
#   .\scripts\02-desplegar.ps1 -Ambiente dev -AutoAprobar
# La salida de cada paso queda en evidencias\ (ignorada por git).
# ==============================================================================
param(
    [Parameter(Mandatory = $true)][ValidateSet('dev', 'qa', 'staging', 'prod')][string]$Ambiente,
    [switch]$SoloPlan,
    [switch]$AutoAprobar
)
. "$PSScriptRoot\comun.ps1"
Test-Ambiente $Ambiente

$region = Get-RegionAmbiente $Ambiente
$varFile = "-var-file=env/$Ambiente.tfvars"
$planFile = "tfplan-$Ambiente"

Write-Paso "1/5 Inicializacion del backend S3 y workspace ($Ambiente / $region)"
Initialize-Backend $Ambiente

Write-Paso '2/5 Formato y validacion del codigo'
Invoke-Terraform -Argumentos 'fmt -check -recursive' -CodigosValidos @(0, 3) | Out-Null
Invoke-Terraform -Argumentos 'validate -no-color' -Log (Get-RutaEvidencia $Ambiente 'validate') | Out-Null

Write-Paso "3/5 Plan de ejecucion ($Ambiente)"
$logPlan = Get-RutaEvidencia $Ambiente 'plan'
Invoke-Terraform -Argumentos "plan $varFile -input=false -no-color -out=$planFile" -Log $logPlan | Out-Null
Write-Ok "Plan guardado en $planFile (evidencia: $logPlan)"

if ($SoloPlan) {
    Write-Ok 'Modo -SoloPlan: no se aplicaron cambios.'
    return
}

Write-Paso "4/5 Control de limites del Learner Lab en $region"
$backends = [int](Get-ValorTfvars -Ambiente $Ambiente -Clave 'cantidad_backends')
$necesarias = 1 + $backends
$total = Get-CantidadEc2 -Region $region
$propias = Get-CantidadEc2 -Region $region -Ambiente $Ambiente
$proyectado = $total - $propias + $necesarias
Write-Host "  EC2 corriendo en la region: $total (de este ambiente: $propias). Tras el apply: $proyectado / $($Global:LimiteEc2PorRegion)"
if ($proyectado -gt $Global:LimiteEc2PorRegion) {
    throw "El apply dejaria $proyectado EC2 en $region y el lab termina las que superen $($Global:LimiteEc2PorRegion). Destruya otro ambiente de esta region primero (.\scripts\05-destruir.ps1)."
}
Write-Ok 'Dentro del limite de EC2 del Learner Lab'

if (-not $AutoAprobar) {
    if (-not (Confirm-Accion "Se aplicara el plan en '$Ambiente' ($region).")) {
        throw 'Apply cancelado por el usuario'
    }
}

Write-Paso "5/5 Apply del plan ($Ambiente)"
$logApply = Get-RutaEvidencia $Ambiente 'apply'
Invoke-Terraform -Argumentos "apply -input=false -no-color $planFile" -Log $logApply | Out-Null
Remove-Item $planFile -ErrorAction SilentlyContinue

Invoke-Terraform -Argumentos 'output -no-color' -Log (Get-RutaEvidencia $Ambiente 'output') | Out-Null
Write-Ok "Ambiente '$Ambiente' desplegado. Siguiente paso: .\scripts\03-verificar.ps1 -Ambiente $Ambiente"
