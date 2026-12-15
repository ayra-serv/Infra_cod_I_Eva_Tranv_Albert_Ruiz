# ==============================================================================
# 06 - Genera capturas PNG en alta resolucion del despliegue de un ambiente
#   - Variables usadas (env\<ambiente>.tfvars)
#   - Salidas de terraform guardadas en evidencias\ (plan, apply, output, state, drift, destroy)
#   - Portal web y API a traves de los ALB (si el ambiente esta desplegado)
# Enmascara Account ID (12 digitos) e IP de administracion antes de renderizar.
# Usa Edge/Chrome en modo headless con escala 2x (por defecto).
# Uso: .\scripts\06-capturas.ps1 -Ambiente dev [-Escala 2] [-SinPortal]
# ==============================================================================
param(
    [Parameter(Mandatory = $true)][ValidateSet('dev', 'qa', 'staging', 'prod')][string]$Ambiente,
    [ValidateRange(1, 4)][int]$Escala = 2,
    [switch]$SinPortal
)
. "$PSScriptRoot\comun.ps1"
Test-Ambiente $Ambiente

$navegador = @(
    "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe",
    "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe",
    "$env:ProgramFiles\Google\Chrome\Application\chrome.exe"
) | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $navegador) { throw 'No se encontro Microsoft Edge ni Google Chrome para generar las capturas' }

$destino = Join-Path $Global:RaizProyecto "capturas\$Ambiente"
if (-not (Test-Path $destino)) { New-Item -ItemType Directory -Path $destino -Force | Out-Null }
$temporal = Join-Path $env:TEMP "capturas-auy1103"
if (-not (Test-Path $temporal)) { New-Item -ItemType Directory -Path $temporal | Out-Null }
$perfil = Join-Path $temporal 'perfil-navegador'

function Protect-Texto {
    param([string]$Texto)
    $t = [regex]::Replace($Texto, '\x1b\[[0-9;]*m', '')                       # codigos de color
    $t = [regex]::Replace($t, '(?<![\d.])\d{12}(?!\d)', '************')        # Account ID
    $t = [regex]::Replace($t, '\b\d{1,3}(\.\d{1,3}){3}/32\b', 'x.x.x.x/32')      # IP de administracion
    $t = [regex]::Replace($t, 'user\d+=[^\s"]+', 'user=********')              # identidad del lab
    return $t
}

function ConvertTo-HtmlEscapado {
    param([string]$Linea)
    return $Linea.Replace('&', '&amp;').Replace('<', '&lt;').Replace('>', '&gt;')
}

function Get-ClaseLinea {
    param([string]$Linea)
    if ($Linea -match '^\s*#') { return 'com' }
    if ($Linea -match 'Error|error_message|\[ERROR\]') { return 'err' }
    if ($Linea -match '^(Plan:|Apply complete|Destroy complete|Success!|No changes)') { return 'ok' }
    if ($Linea -match '^\s*\+ ') { return 'add' }
    if ($Linea -match '^\s*- ') { return 'del' }
    if ($Linea -match '^\s*~ ') { return 'chg' }
    if ($Linea -match '^>|^\$ ') { return 'cmd' }
    if ($Linea -match '^\s*[a-z_]+\s+=') { return 'var' }
    return ''
}

function New-CapturaTexto {
    param([string]$Titulo, [string]$Subtitulo, [string[]]$Lineas, [string]$Archivo)
    $html = New-Object System.Text.StringBuilder
    [void]$html.Append(@"
<!DOCTYPE html><html><head><meta charset="utf-8"><style>
body{margin:0;background:#0d1117;font-family:Consolas,'Cascadia Mono',monospace;}
.barra{background:#161b22;color:#e6edf3;padding:14px 22px;border-bottom:1px solid #30363d;font-family:'Segoe UI',sans-serif;}
.barra b{font-size:20px}.barra span{display:block;color:#8b949e;font-size:14px;margin-top:4px}
pre{margin:0;padding:18px 22px;color:#c9d1d9;font-size:15px;line-height:20px;white-space:pre-wrap;word-break:break-all}
.add{color:#3fb950}.del{color:#f85149}.chg{color:#d29922}.ok{color:#3fb950;font-weight:bold}
.err{color:#ff7b72;font-weight:bold}.cmd{color:#79c0ff}.com{color:#8b949e}.var{color:#d2a8ff}
</style></head><body><div class="barra"><b>$(ConvertTo-HtmlEscapado $Titulo)</b><span>$(ConvertTo-HtmlEscapado $Subtitulo)</span></div><pre>
"@)
    foreach ($l in $Lineas) {
        $clase = Get-ClaseLinea $l
        $e = ConvertTo-HtmlEscapado $l
        if ($clase) { [void]$html.Append("<span class=""$clase"">$e</span>`n") } else { [void]$html.Append("$e`n") }
    }
    [void]$html.Append('</pre></body></html>')
    $rutaHtml = Join-Path $temporal ($Archivo + '.html')
    [System.IO.File]::WriteAllText($rutaHtml, $html.ToString(), (New-Object System.Text.UTF8Encoding($false)))
    $alto = [Math]::Max(300, 110 + ($Lineas.Count * 20) + 40)
    $maxLen = ($Lineas | Measure-Object -Property Length -Maximum).Maximum
    $ancho = [int][Math]::Max(1500, [Math]::Min(2400, $maxLen * 8.4 + 70))
    Save-Captura -Url ("file:///" + $rutaHtml.Replace('\', '/')) -Ancho $ancho -Alto $alto -Archivo $Archivo
}

function Save-Captura {
    param([string]$Url, [int]$Ancho, [int]$Alto, [string]$Archivo)
    $png = Join-Path $destino ($Archivo + '.png')
    if (Test-Path $png) { Remove-Item $png }
    $argumentos = @('--headless=new', '--disable-gpu', '--hide-scrollbars', "--user-data-dir=""$perfil""",
        "--force-device-scale-factor=$Escala", "--window-size=$Ancho,$Alto", "--screenshot=""$png""", $Url)
    Start-Process -FilePath $navegador -ArgumentList $argumentos -Wait -WindowStyle Hidden
    if (Test-Path $png) { Write-Ok ("{0}.png ({1}x{2} px)" -f $Archivo, ($Ancho * $Escala), ($Alto * $Escala)) }
    else { Write-Aviso "No se genero $Archivo.png" }
}

# Devuelve las lineas del archivo de evidencia mas reciente de un paso (o $null).
# Con -Contiene, elige el mas reciente cuyo contenido coincide con la expresion regular.
function Get-Evidencia {
    param([string]$Paso, [string]$Contiene)
    $archivos = Get-ChildItem (Join-Path $Global:RaizProyecto 'evidencias') -Filter "*_$Ambiente`_$Paso.txt" -ErrorAction SilentlyContinue |
        Sort-Object Name
    if ($Contiene) {
        $archivos = $archivos | Where-Object { (Get-Content $_.FullName -Raw) -match $Contiene }
    }
    $f = $archivos | Select-Object -Last 1
    if (-not $f) { return $null }
    $texto = Protect-Texto (Get-Content $f.FullName -Raw)
    return , @($texto -split "`r?`n")
}

function Select-Fragmento {
    param([string[]]$Lineas, [int]$Inicio, [int]$Final)
    if ($Lineas.Count -le ($Inicio + $Final + 5)) { return $Lineas }
    $omitidas = $Lineas.Count - $Inicio - $Final
    # Ojo: en PowerShell 0..-1 devuelve el primer y el ultimo elemento; con Inicio = 0 la cabecera va vacia
    $cabecera = if ($Inicio -gt 0) { @($Lineas[0..($Inicio - 1)]) } else { @() }
    $cola = @($Lineas[($Lineas.Count - $Final)..($Lineas.Count - 1)])
    # Las lineas de resumen del tramo omitido (ej. "Plan: 0 to add, 0 to change, 44 to destroy") se conservan
    $resumen = @($Lineas[$Inicio..($Lineas.Count - $Final - 1)] | Where-Object { $_ -match '^(Plan:|> )' })
    $nota = @("   ... ($omitidas lineas omitidas; salida completa en evidencias\) ...")
    if ($resumen.Count) { $nota += $resumen + @("   ...") }
    return $cabecera + $nota + @('') + $cola
}

Write-Paso "Capturas en alta resolucion ($Ambiente, escala ${Escala}x) -> capturas\$Ambiente"
$region = Get-RegionAmbiente $Ambiente

# 1. Variables del ambiente
$tfvars = Protect-Texto (Get-Content "env\$Ambiente.tfvars" -Raw)
New-CapturaTexto -Titulo "env/$Ambiente.tfvars - variables del ambiente $($Ambiente.ToUpper())" `
    -Subtitulo "terraform plan -var-file=env/$Ambiente.tfvars  |  region $region" `
    -Lineas ($tfvars -split "`r?`n") -Archivo '01_variables_tfvars'

# 2. Salidas de Terraform
$pasos = @(
    @{ Paso = 'plan';   Contiene = 'module\.vpc\.aws_vpc\.this\[0\] will be created';           Archivo = '02a_plan_despliegue';       Titulo = 'terraform plan (despliegue inicial)';            Inicio = 30; Final = 70 },
    @{ Paso = 'apply';  Contiene = 'aws_db_instance\.this\[0\]: Creation complete';              Archivo = '02b_apply_despliegue';      Titulo = 'terraform apply (despliegue inicial)';           Inicio = 0;  Final = 75 },
    @{ Paso = 'plan';   Contiene = 'aws_ssm_parameter\.manifiesto\[0\] will be created';         Archivo = '03a_plan_objetos_nuevos';   Titulo = 'terraform plan (incorporacion de nuevos objetos)'; Inicio = 0;  Final = 75 },
    @{ Paso = 'apply';  Contiene = 'aws_ssm_parameter\.manifiesto\[0\]: Creation complete';      Archivo = '03b_apply_objetos_nuevos';  Titulo = 'terraform apply (incorporacion de nuevos objetos)'; Inicio = 0;  Final = 12 },
    @{ Paso = 'plan';   Contiene = 'must be replaced';                                           Archivo = '03c_plan_actualizacion';    Titulo = 'terraform plan (actualizacion del portal)';      Inicio = 0;  Final = 60 },
    @{ Paso = 'output';         Contiene = $null; Archivo = '04_terraform_output';     Titulo = 'terraform output';                   Inicio = 0;  Final = 0 },
    @{ Paso = 'state-list';     Contiene = $null; Archivo = '05_terraform_state_list'; Titulo = 'terraform state list (backend S3)';  Inicio = 0;  Final = 0 },
    @{ Paso = 'verificacion';   Contiene = $null; Archivo = '06_verificacion';         Titulo = 'Verificacion de recursos desplegados'; Inicio = 0; Final = 0 },
    @{ Paso = 'validaciones-resumen'; Contiene = $null; Archivo = '06b_validaciones_item2'; Titulo = 'Validaciones y preconditions (region, politica prod, workspace)'; Inicio = 0; Final = 0 },
    @{ Paso = 'drift';          Contiene = $null; Archivo = '07_drift';                Titulo = 'Deteccion y correccion de drift';    Inicio = 60; Final = 140 },
    @{ Paso = 'status-terraform'; Contiene = $null; Archivo = '09a_status_terraform';  Titulo = 'Status del despliegue: estado de Terraform';  Inicio = 0; Final = 0 },
    @{ Paso = 'status-aws';     Contiene = $null; Archivo = '09b_status_recursos_aws'; Titulo = 'Status del despliegue: recursos en AWS gestionados por Terraform y cronologia de comandos'; Inicio = 0; Final = 0 },
    @{ Paso = 'destroy';        Contiene = $null; Archivo = '10a_terraform_destroy';   Titulo = 'terraform destroy (cierre del ciclo de vida)'; Inicio = 0;  Final = 60 },
    @{ Paso = 'post-destroy';   Contiene = $null; Archivo = '10b_verificacion_post_destroy'; Titulo = 'Verificacion posterior al destroy: estado vacio y AWS sin recursos'; Inicio = 0; Final = 0 }
)
foreach ($p in $pasos) {
    $lineas = Get-Evidencia -Paso $p.Paso -Contiene $p.Contiene
    if (-not $lineas) { Write-Aviso "Sin evidencia de '$($p.Paso)' para $Ambiente (se omite)"; continue }
    if ($p.Final -gt 0) { $lineas = Select-Fragmento -Lineas $lineas -Inicio $p.Inicio -Final $p.Final }
    New-CapturaTexto -Titulo "$($p.Titulo) - ambiente $($Ambiente.ToUpper())" `
        -Subtitulo "workspace $Ambiente  |  -var-file=env/$Ambiente.tfvars  |  region $region" `
        -Lineas $lineas -Archivo $p.Archivo
}

# 3. Portal web y API a traves de los ALB
if (-not $SinPortal) {
    Initialize-Backend $Ambiente
    $web = terraform output -raw url_alb_web 2>$null
    $api = terraform output -raw url_alb_api 2>$null
    if ($LASTEXITCODE -eq 0 -and $web -like 'http*') {
        # El navegador headless puede tener bloqueada la navegacion HTTP externa
        # (ERR_BLOCKED_BY_CLIENT). Se descarga el HTML real servido por el ALB y se
        # renderiza localmente dentro de una barra que muestra la URL de origen.
        $html = (Invoke-WebRequest -Uri $web -UseBasicParsing -TimeoutSec 20).Content
        $rutaPortal = Join-Path $temporal 'portal.html'
        [System.IO.File]::WriteAllText($rutaPortal, $html, (New-Object System.Text.UTF8Encoding($false)))
        $marco = @"
<!DOCTYPE html><html><head><meta charset="utf-8"><style>
body{margin:0;font-family:'Segoe UI',sans-serif;background:#dee1e6}
.barra{display:flex;align-items:center;gap:10px;padding:10px 16px;background:#dee1e6}
.url{flex:1;background:#fff;border-radius:16px;padding:7px 16px;font-size:14px;color:#202124}
.punto{width:12px;height:12px;border-radius:50%;display:inline-block}
iframe{border:0;width:100%;height:calc(100vh - 52px);background:#fff;display:block}
</style></head><body>
<div class="barra"><span class="punto" style="background:#ff5f57"></span><span class="punto" style="background:#febc2e"></span><span class="punto" style="background:#28c840"></span>
<div class="url">&#128274;&#xFE0E; $web</div></div>
<iframe src="portal.html"></iframe></body></html>
"@
        $rutaMarco = Join-Path $temporal 'portal_marco.html'
        [System.IO.File]::WriteAllText($rutaMarco, $marco, (New-Object System.Text.UTF8Encoding($false)))
        Save-Captura -Url ("file:///" + $rutaMarco.Replace('\', '/')) -Ancho 1280 -Alto 980 -Archivo '08a_portal_web_alb'

        # API: varias llamadas seguidas para evidenciar el balanceo entre backends
        $lineasApi = @("> Invoke-WebRequest $api   (6 solicitudes consecutivas al ALB API)", '')
        1..6 | ForEach-Object {
            $r = Invoke-WebRequest -Uri $api -UseBasicParsing -TimeoutSec 20
            $j = $r.Content | ConvertFrom-Json
            $lineasApi += ("# Solicitud {0}: HTTP {1} -> {2} ({3})" -f $_, $r.StatusCode, $j.instance_id, $j.availability_zone)
            $lineasApi += ($r.Content.Trim() -split "`r?`n")
            $lineasApi += ''
        }
        New-CapturaTexto -Titulo "Respuesta del ALB API - balanceo entre backends ($($Ambiente.ToUpper()))" `
            -Subtitulo $api -Lineas $lineasApi -Archivo '08b_api_backend_alb'
    } else {
        Write-Aviso 'El ambiente no esta desplegado: se omiten las capturas del portal'
    }
}

Remove-Item $perfil -Recurse -Force -ErrorAction SilentlyContinue
Write-Ok "Capturas listas en $destino"
