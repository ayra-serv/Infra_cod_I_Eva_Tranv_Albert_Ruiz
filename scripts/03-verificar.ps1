# ==============================================================================
# 03 - Verifica que los recursos desplegados coinciden con lo declarado
#   outputs -> state list -> HTTP a los ALB -> EC2/RDS por AWS CLI -> objetos nuevos
# Uso: .\scripts\03-verificar.ps1 -Ambiente dev
# ==============================================================================
param(
    [Parameter(Mandatory = $true)][ValidateSet('dev', 'qa', 'staging', 'prod')][string]$Ambiente,
    [int]$EsperaMaximaSeg = 300
)
. "$PSScriptRoot\comun.ps1"
Test-Ambiente $Ambiente
$region = Get-RegionAmbiente $Ambiente

Initialize-Backend $Ambiente

Write-Paso '1/5 Outputs y recursos en el estado remoto'
Invoke-Terraform -Argumentos 'output -no-color' -Log (Get-RutaEvidencia $Ambiente 'verificar-output') | Out-Null
Invoke-Terraform -Argumentos 'state list' -Log (Get-RutaEvidencia $Ambiente 'state-list') | Out-Null

Write-Paso '2/5 Respuesta HTTP de los balanceadores (espera health checks)'
foreach ($salida in @('url_alb_web', 'url_alb_api')) {
    $url = terraform output -raw $salida
    $limite = (Get-Date).AddSeconds($EsperaMaximaSeg)
    $ok = $false
    while ((Get-Date) -lt $limite) {
        try {
            $r = Invoke-WebRequest -Uri $url -UseBasicParsing -TimeoutSec 10
            if ($r.StatusCode -eq 200) { $ok = $true; break }
        } catch { }
        Write-Host "  esperando $url ..." -ForegroundColor DarkGray
        Start-Sleep -Seconds 15
    }
    if ($ok) {
        Write-Ok "$salida -> $url (HTTP 200)"
        if ($salida -eq 'url_alb_api') {
            # Varias llamadas para evidenciar el balanceo entre backends
            1..4 | ForEach-Object {
                $json = (Invoke-WebRequest -Uri $url -UseBasicParsing -TimeoutSec 10).Content | ConvertFrom-Json
                Write-Host "    respuesta $_ : instancia $($json.instance_id) en $($json.availability_zone)"
            }
        }
    } else {
        Write-Aviso "$salida -> $url no respondio 200 en $EsperaMaximaSeg s (revise Target Groups en la consola)"
    }
}

Write-Paso "3/5 Instancias EC2 del ambiente en AWS ($region)"
aws ec2 describe-instances --region $region `
    --filters "Name=tag:Environment,Values=$($Ambiente.ToUpper())" 'Name=instance-state-name,Values=pending,running' `
    --query 'Reservations[].Instances[].{Nombre:Tags[?Key==`Name`]|[0].Value,Tipo:InstanceType,Zona:Placement.AvailabilityZone,Estado:State.Name}' `
    --output table

Write-Paso '4/5 Base de datos RDS'
$endpoint = terraform output -raw bd_endpoint
aws rds describe-db-instances --region $region `
    --query "DBInstances[?Endpoint.Address=='$endpoint'].{Id:DBInstanceIdentifier,Clase:DBInstanceClass,Estado:DBInstanceStatus,MultiAZ:MultiAZ,Proteccion:DeletionProtection}" `
    --output table

Write-Paso '5/5 Objetos nuevos (Item I paso 5)'
$incorporados = Get-ValorTfvars -Ambiente $Ambiente -Clave 'incorporar_objetos_nuevos'
if ($incorporados -eq 'true') {
    $objetos = terraform output -json objetos_nuevos | ConvertFrom-Json
    aws secretsmanager describe-secret --region $region --secret-id $objetos.secreto_bd --query '{Nombre:Name,Creado:CreatedDate}' --output table
    Write-Host '  Manifiesto del despliegue en SSM Parameter Store:'
    aws ssm get-parameter --region $region --name $objetos.manifiesto --query 'Parameter.Value' --output text
    aws cloudwatch describe-alarms --region $region --alarm-names $objetos.alarma `
        --query 'MetricAlarms[].{Alarma:AlarmName,Estado:StateValue,Metrica:MetricName}' --output table
} else {
    Write-Aviso "incorporar_objetos_nuevos = false en env\$Ambiente.tfvars (cambielo a true y vuelva a ejecutar 02-desplegar.ps1)"
}

Write-Ok "Verificacion de '$Ambiente' terminada"
