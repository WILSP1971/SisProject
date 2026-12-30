# =====================================================================
# SisProject · funciones comunes de los scripts de Windows (PowerShell 4+, Windows Server 2012 R2)
# =====================================================================
$ErrorActionPreference = 'Stop'

function Paso([string]$t)  { Write-Host ""; Write-Host "== $t" -ForegroundColor Cyan }
function Ok([string]$t)    { Write-Host "   OK  $t" -ForegroundColor Green }
function Aviso([string]$t) { Write-Host "   !!  $t" -ForegroundColor Yellow }
function Falla([string]$t) { Write-Host "   XX  $t" -ForegroundColor Red; throw $t }

function Exigir-Administrador {
  $p = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
  if (-not $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Falla 'Ejecute PowerShell como Administrador (clic derecho > Ejecutar como administrador).'
  }
}

# Lee un archivo .env (CLAVE=valor) como tabla
function Leer-Env([string]$ruta) {
  $t = @{}
  if (-not (Test-Path $ruta)) { return $t }
  foreach ($linea in [IO.File]::ReadAllLines($ruta)) {
    if ($linea -match '^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*?)\s*$') {
      $v = $Matches[2]
      if ($v.Length -ge 2 -and (($v.StartsWith('"') -and $v.EndsWith('"')) -or ($v.StartsWith("'") -and $v.EndsWith("'")))) { $v = $v.Substring(1, $v.Length - 2) }
      $t[$Matches[1]] = $v
    }
  }
  return $t
}

# Carga el .env en las variables de entorno de este proceso (para compilar y migrar)
function Cargar-Env([string]$ruta) {
  $t = Leer-Env $ruta
  foreach ($k in $t.Keys) { [Environment]::SetEnvironmentVariable($k, $t[$k], 'Process') }
  return $t
}

# Agrega o reemplaza CLAVE=valor en el .env (UTF-8 sin BOM)
function Fijar-Env([string]$ruta, [string]$clave, [string]$valor) {
  $lineas = New-Object System.Collections.Generic.List[string]
  if (Test-Path $ruta) { $lineas.AddRange([IO.File]::ReadAllLines($ruta)) }
  $hecho = $false
  for ($i = 0; $i -lt $lineas.Count; $i++) {
    if ($lineas[$i] -match "^\s*$([regex]::Escape($clave))\s*=") { $lineas[$i] = "$clave=$valor"; $hecho = $true }
  }
  if (-not $hecho) { $lineas.Add("$clave=$valor") }
  [IO.File]::WriteAllLines($ruta, $lineas, (New-Object Text.UTF8Encoding($false)))
}

function Escribir-Utf8([string]$ruta, [string]$texto) {
  [IO.File]::WriteAllText($ruta, $texto, (New-Object Text.UTF8Encoding($false)))
}

# Ejecuta un programa externo y falla si devuelve error
function Ejecutar([string]$exe, [string[]]$argumentos, [string]$descripcion) {
  & $exe @argumentos
  if ($LASTEXITCODE -ne 0) { Falla "$descripcion (código $LASTEXITCODE)" }
}

function Buscar-Psql {
  $c = Get-Command psql -ErrorAction SilentlyContinue
  if ($c) { return $c.Path }
  $cand = Get-ChildItem 'C:\Program Files\PostgreSQL\*\bin\psql.exe' -ErrorAction SilentlyContinue |
          Sort-Object { [int]($_.Directory.Parent.Name -replace '\D', '') } -Descending | Select-Object -First 1
  if (-not $cand) { Falla 'No se encontró psql.exe (PostgreSQL). Agregue C:\Program Files\PostgreSQL\16\bin al PATH.' }
  $env:Path = "$($cand.DirectoryName);$env:Path"
  return $cand.FullName
}

function Buscar-Nssm([string]$sugerido) {
  if ($sugerido -and (Test-Path $sugerido)) { return $sugerido }
  $c = Get-Command nssm -ErrorAction SilentlyContinue
  if ($c) { return $c.Path }
  foreach ($r in @('C:\nssm\win64\nssm.exe', 'C:\nssm\nssm.exe', 'C:\Program Files\nssm\win64\nssm.exe', 'C:\tools\nssm\win64\nssm.exe')) {
    if (Test-Path $r) { return $r }
  }
  Falla 'No se encontró nssm.exe. Indíquelo con -Nssm "C:\ruta\nssm.exe" o agréguelo al PATH.'
}

# Devuelve la ruta de un python.exe que funcione. Orden: variable SISPROJECT_PYTHON, python del PATH,
# instalaciones conocidas (para todos los usuarios o por usuario, la versión más nueva) y por último el
# lanzador py. Cada candidato se prueba de verdad: py.exe puede existir y no encontrar ningún Python
# ("No installed Python found!"), por ejemplo si Python se instaló solo para otro usuario.
function Buscar-Python {
  $candidatos = @()
  if ($env:SISPROJECT_PYTHON) { $candidatos += $env:SISPROJECT_PYTHON }
  $cmd = Get-Command python -ErrorAction SilentlyContinue
  if ($cmd -and $cmd.Path -notlike '*WindowsApps*') { $candidatos += $cmd.Path }
  $candidatos += @(Get-ChildItem 'C:\Program Files\Python3*\python.exe', 'C:\Users\*\AppData\Local\Programs\Python\Python3*\python.exe' -ErrorAction SilentlyContinue |
    Sort-Object { [int]($_.Directory.Name -replace '\D', '') } -Descending | ForEach-Object { $_.FullName })
  foreach ($p in $candidatos) {
    if (-not (Test-Path $p)) { continue }
    # try/catch: en Windows PowerShell, con ErrorActionPreference=Stop un texto en stderr detiene el script
    try { $v = & $p -c 'import sys; print(sys.version_info[0])' 2>$null } catch { continue }
    if ($LASTEXITCODE -eq 0 -and "$v".Trim() -eq '3') { $global:LASTEXITCODE = 0; return $p }
  }
  $py = Get-Command py -ErrorAction SilentlyContinue
  if ($py) {
    $ruta = $null
    try { $ruta = & $py.Path -3 -c 'import sys; print(sys.executable)' 2>$null } catch { $ruta = $null }
    if ($LASTEXITCODE -eq 0 -and $ruta -and (Test-Path "$ruta".Trim())) { $global:LASTEXITCODE = 0; return "$ruta".Trim() }
  }
  $global:LASTEXITCODE = 0
  Falla 'No se encontró Python 3. Instálelo para todos los usuarios o indique la ruta con $env:SISPROJECT_PYTHON = "C:\ruta\python.exe"'
}

# Espera a que una URL responda 2xx/3xx
function Esperar-Url([string]$url, [int]$segundos = 60) {
  $hasta = (Get-Date).AddSeconds($segundos)
  while ((Get-Date) -lt $hasta) {
    try {
      $r = Invoke-WebRequest -Uri $url -UseBasicParsing -TimeoutSec 5 -MaximumRedirection 0 -ErrorAction Stop
      if ($r.StatusCode -lt 400) { return $true }
    } catch {
      if ($_.Exception.Response -and [int]$_.Exception.Response.StatusCode -lt 400) { return $true }
    }
    Start-Sleep -Seconds 2
  }
  return $false
}

# Copia una carpeta completa con robocopy (códigos 0-7 = éxito)
function Copiar-Carpeta([string]$origen, [string]$destino) {
  & robocopy $origen $destino /E /NFL /NDL /NJH /NJS /NP | Out-Null
  if ($LASTEXITCODE -ge 8) { Falla "robocopy no pudo copiar $origen" }
  $global:LASTEXITCODE = 0
}
