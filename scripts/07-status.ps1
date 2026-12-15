# ==============================================================================
# 07 - Status del despliegue: evidencia de que la infraestructura fue desplegada
#      y es administrada por Terraform
#   A. Terraform: version, backend, workspaces, estado remoto (serial/lineage),
#      recursos administrados, plan sin cambios y outputs
#   B. AWS: recursos con la etiqueta GestionadoPor=Terraform del ambiente y
#      cronologia de los comandos ejecutados (evidencias\)
# Genera evidencias\<fecha>_<ambiente>_status-terraform.txt y _status-aws.txt
# (Account ID e IP enmascarados). Luego: .\scripts\06-capturas.ps1
# Uso: .\scripts\07-status.ps1 -Ambiente dev
# ==============================================================================
param(
    [Parameter(Mandatory = $true)][ValidateSet('dev', 'qa', 'staging', 'prod')][string]$Ambiente
)
. "$PSScriptRoot\comun.ps1"
Test-Ambiente $Ambiente
$region = Get-RegionAmbiente $Ambiente

function Protect-Linea {
    param([string]$t)
    $t = [regex]::Replace($t, '\x1b\[[0-9;]*m', '')
    $t = [regex]::Replace($t, '(?<![\d.])\d{12}(?!\d)', '************')
    $t = [regex]::Replace($t, '\b\d{1,3}(\.\d{1,3}){3}/32\b', 'x.x.x.x/32')
    $t = [regex]::Replace($t, 'user\d+=[^\s"]+', 'user=********')
    return $t
}

$salida = New-Object System.Collections.Generic.List[string]
function Add-Comando {
    param([string]$Titulo, [string]$Comando, [scriptblock]$Bloque)
    $salida.Add('')
    $salida.Add("# $Titulo")
    $salida.Add("> $Comando")
    $r = & $Bloque 2>&1 | ForEach-Object { "$_" }
    foreach ($l in $r) { $salida.Add((Protect-Linea $l)) }
    Write-Ok $Titulo
}
function Save-Evidencia {
    param([string]$Paso)
    $ruta = Get-RutaEvidencia $Ambiente $Paso
    [System.IO.File]::WriteAllLines($ruta, $salida, (New-Object System.Text.UTF8Encoding($false)))
    Write-Ok "Evidencia: $(Split-Path $ruta -Leaf)"
    $salida.Clear()
}

Initialize-Backend $Ambiente

# ------------------------------------------------------------------------------
# A. Estado de Terraform
# ------------------------------------------------------------------------------
Write-Paso "A. Status de Terraform ($Ambiente / $region)"
$salida.Add("STATUS DEL DESPLIEGUE CON TERRAFORM - ambiente $($Ambiente.ToUpper()) - $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')")

Add-Comando 'Version de Terraform y providers' 'terraform version' {
    terraform version | Where-Object { $_ -notmatch 'out of date|latest version|You can update|^\s*$' }
}

Add-Comando 'Backend remoto configurado (backend.hcl)' 'Get-Content backend.hcl' {
    Get-Content backend.hcl | Where-Object { $_ -notmatch '^\s*#' -and $_.Trim() }
}

Add-Comando 'Workspaces (un estado por ambiente; * = activo)' 'terraform workspace list' { terraform workspace list }

Add-Comando 'Estado remoto en S3 (metadatos del tfstate)' 'terraform state pull | ConvertFrom-Json' {
    $st = (terraform state pull) -join "`n" | ConvertFrom-Json
    $administrados = @($st.resources | Where-Object { $_.mode -eq 'managed' })
    $instancias = ($administrados | ForEach-Object { @($_.instances).Count } | Measure-Object -Sum).Sum
    "terraform_version : $($st.terraform_version)"
    "serial            : $($st.serial)   (cada apply incrementa la version del estado)"
    "lineage           : $($st.lineage)"
    "recursos managed  : $($administrados.Count) bloques / $instancias instancias de recurso"
    "data sources      : $(@($st.resources | Where-Object { $_.mode -eq 'data' }).Count)"
    "modulos           : $((@($administrados | Where-Object { $_.module } | ForEach-Object { $_.module -replace '\[.*','' }) | Sort-Object -Unique) -join ', ')"
}

Add-Comando 'Recursos administrados por Terraform' 'terraform state list' {
    $lista = terraform state list
    $lista
    ''
    "Total: $(@($lista).Count) recursos en el estado"
}

Add-Comando 'Plan contra la infraestructura real (0 = sin diferencias)' "terraform plan -var-file=env/$Ambiente.tfvars -detailed-exitcode" {
    $p = cmd /c "terraform plan -var-file=env/$Ambiente.tfvars -input=false -no-color -detailed-exitcode -lock=false 2>&1"
    $codigo = $LASTEXITCODE
    $p | Where-Object { $_ -match 'No changes|Plan:|Error|matches the configuration' }
    "codigo de salida: $codigo"
}

Add-Comando 'Outputs del despliegue' 'terraform output' {
    cmd /c 'terraform output -no-color 2>&1' | Where-Object { $_ -notmatch '^\s*$' }
}
Save-Evidencia 'status-terraform'

# ------------------------------------------------------------------------------
# B. Recursos en AWS etiquetados por Terraform y cronologia de comandos
# ------------------------------------------------------------------------------
Write-Paso "B. Recursos en AWS creados por Terraform ($region)"
$salida.Add("RECURSOS EN AWS CON ETIQUETA GestionadoPor=Terraform - ambiente $($Ambiente.ToUpper()) - region $region")

Add-Comando 'Recursos etiquetados por Terraform (default_tags del provider)' `
    "aws resourcegroupstaggingapi get-resources --tag-filters Key=GestionadoPor,Values=Terraform Key=Environment,Values=$($Ambiente.ToUpper())" {
    $json = aws resourcegroupstaggingapi get-resources --region $region `
        --tag-filters "Key=GestionadoPor,Values=Terraform" "Key=Environment,Values=$($Ambiente.ToUpper())" --output json | Out-String | ConvertFrom-Json
    # La API de etiquetas conserva por un tiempo recursos ya eliminados (ej. la EC2
    # reemplazada): se descartan instancias, subredes y volumenes que ya no existen
    $vivos = @{}
    (aws ec2 describe-instances --region $region --filters 'Name=instance-state-name,Values=pending,running,stopping,stopped' --query 'Reservations[].Instances[].InstanceId' --output text) -split '\s+' | ForEach-Object { if ($_) { $vivos[$_] = $true } }
    (aws ec2 describe-subnets --region $region --query 'Subnets[].SubnetId' --output text) -split '\s+' | ForEach-Object { if ($_) { $vivos[$_] = $true } }
    (aws ec2 describe-volumes --region $region --query 'Volumes[].VolumeId' --output text) -split '\s+' | ForEach-Object { if ($_) { $vivos[$_] = $true } }
    $descartados = 0
    $filas = foreach ($r in $json.ResourceTagMappingList) {
        $arn = $r.ResourceARN
        $partes = $arn -split ':', 6
        $servicio = $partes[2]
        $recurso = $partes[5]
        if ($recurso -match '^(instance|subnet|volume)/(.+)$' -and -not $vivos.ContainsKey($Matches[2])) { $descartados++; continue }
        $nombre = ($r.Tags | Where-Object Key -eq 'Name').Value
        $ws = ($r.Tags | Where-Object Key -eq 'Workspace').Value
        [pscustomobject]@{ Servicio = $servicio; Recurso = ($recurso -replace '^(\w[\w-]*)[/:].*$', '$1'); Id = ($recurso -replace '^[\w-]+[/:]', ''); Nombre = $nombre; Workspace = $ws }
    }
    $filas | Sort-Object Servicio, Recurso | Format-Table -AutoSize | Out-String -Width 220 | ForEach-Object { $_ -split "`r?`n" } | Where-Object { $_.Trim() }
    ''
    "Total: $(@($filas).Count) recursos existentes en AWS con GestionadoPor=Terraform y Environment=$($Ambiente.ToUpper())"
    if ($descartados) { "($descartados recursos ya eliminados por Terraform, aun en cache de la API de etiquetas, no se listan)" }
    ($filas | Group-Object Servicio | ForEach-Object { "  $($_.Name): $($_.Count)" })
}

Add-Comando 'Cronologia de comandos Terraform ejecutados (archivos en evidencias\)' "Get-ChildItem evidencias -Filter *_$Ambiente`_*.txt" {
    $nombres = @{ validate = 'terraform validate'; plan = 'terraform plan'; apply = 'terraform apply'; output = 'terraform output'
        'state-list' = 'terraform state list'; 'verificar-output' = 'terraform output (verificacion)'; drift = 'plan -refresh-only + apply (drift)'
        destroy = 'terraform destroy'; verificacion = 'verificacion HTTP/AWS CLI'; validaciones = 'pruebas de validaciones'
        'validaciones-resumen' = 'resumen de validaciones'; 'status-terraform' = 'status de Terraform' }
    Get-ChildItem (Join-Path $Global:RaizProyecto 'evidencias') -Filter "*_$Ambiente`_*.txt" | Sort-Object Name | ForEach-Object {
        if ($_.BaseName -match '^(\d{8})-(\d{2})(\d{2})(\d{2})_[^_]+_(.+)$') {
            $paso = $Matches[5]
            if ($paso -like 'status*') { return }   # el propio status no forma parte de la cronologia
            $resumen = ''
            $contenido = Get-Content $_.FullName -Raw
            if ($paso -like 'validaciones*') {
                $resumen = '{0} configuraciones invalidas rechazadas (esperado)' -f ([regex]::Matches($contenido, 'Error: ')).Count
            } else {
                # Prioridad: resultado final (apply/destroy) > plan > sin cambios > validate
                foreach ($patron in @('Apply complete! Resources: [^\r\n.]+', 'Destroy complete! Resources: [^\r\n.]+',
                        'Plan: \d+ to add, \d+ to change, \d+ to destroy', 'No changes', 'Success! The configuration is valid')) {
                    $m = [regex]::Match($contenido, $patron)
                    if ($m.Success) { $resumen = $m.Value; break }
                }
            }
            $texto = if ($nombres.ContainsKey($paso)) { $nombres[$paso] } else { $paso }
            '{0}:{1}:{2}  {3,-36} {4}' -f $Matches[2], $Matches[3], $Matches[4], $texto, $resumen
        }
    }
}
Save-Evidencia 'status-aws'

Write-Ok "Status listo. Para generar las capturas: .\scripts\06-capturas.ps1 -Ambiente $Ambiente"
