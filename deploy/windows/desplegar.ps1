# =====================================================================
# SisProject · publicar una actualización en Windows Server (IIS)
#
#   cd C:\SisProject\app
#   powershell -ExecutionPolicy Bypass -File deploy\windows\desplegar.ps1            # trae lo último de git
#   powershell -ExecutionPolicy Bypass -File deploy\windows\desplegar.ps1 -SinGit    # usa el código actual
#
# Pasos: código · dependencias · claves push · migraciones · compilación · publicación de la web
#        · analítica (Python) · reinicio de servicios · verificación.
# =====================================================================
param(
  [switch]$SinGit,
  [string]$Base = '',   # por defecto: la carpeta que contiene app
  [string]$Nssm = ''
)
# Cualquier error detiene el script con código 1 (PowerShell 4 con -File no siempre lo hace solo)
trap { Write-Host "   XX  $_" -ForegroundColor Red; exit 1 }
. (Join-Path $PSScriptRoot 'comun.ps1')
Exigir-Administrador

$App     = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
if (-not $Base) { $Base = Split-Path $App -Parent }
$Config  = Join-Path $Base 'config\.env'
$Releases = Join-Path $Base 'releases\web'
if (-not (Test-Path $Config)) { Falla "No existe $Config. Ejecute primero deploy\windows\instalar.ps1" }
$inicio = Get-Date
Set-Location $App

# ---------------------------------------------------------------------
Paso '1/8 Código fuente'
if ($SinGit) { Ok 'Se usa el código actual' }
else {
  Ejecutar 'git' @('pull', '--ff-only') 'git pull falló (¿cambios locales sin subir?)'
  Ok "Código actualizado ($((git rev-parse --short HEAD) 2>$null))"
}

# ---------------------------------------------------------------------
Paso '2/8 Dependencias Node (pnpm)'
$env:CI = 'true'
if (-not (Get-Command pnpm -ErrorAction SilentlyContinue)) {
  Ejecutar 'npm' @('install', '-g', 'pnpm@9') 'No se pudo instalar pnpm'
}
# node-linker=hoisted: node_modules plano (como npm), sin enlaces a node_modules\.pnpm. Necesario en Windows:
# la salida standalone de Next.js se copia con robocopy, que convierte esos enlaces en carpetas y rompe la
# estructura de pnpm (MODULE_NOT_FOUND al iniciar la web). confirmModulesPurge=false: rehace node_modules sin preguntar.
Ejecutar 'pnpm' @('install', '--frozen-lockfile', '--config.node-linker=hoisted', '--config.confirmModulesPurge=false') 'pnpm install falló'
Ok 'Dependencias instaladas'

# ---------------------------------------------------------------------
Paso '3/8 Claves de notificaciones push (VAPID)'
$cfg = Leer-Env $Config
if (-not $cfg['VAPID_PUBLICA'] -or -not $cfg['VAPID_PRIVADA']) {
  Push-Location (Join-Path $App 'apps\api')
  $claves = node -e "const w=require('web-push');const k=w.generateVAPIDKeys();process.stdout.write(k.publicKey+' '+k.privateKey)"
  Pop-Location
  if (-not $claves -or -not $claves.Contains(' ')) { Falla 'No se pudieron generar las claves VAPID' }
  $partes = $claves.Split(' ')
  Fijar-Env $Config 'VAPID_PUBLICA' $partes[0]
  Fijar-Env $Config 'VAPID_PRIVADA' $partes[1]
  Ok 'Claves VAPID generadas'
} else { Ok 'Claves VAPID presentes' }

# ---------------------------------------------------------------------
Paso '4/8 Migraciones de la base de datos'
$cfg = Cargar-Env $Config
Buscar-Psql | Out-Null
Ejecutar 'powershell' @('-ExecutionPolicy', 'Bypass', '-File', (Join-Path $App 'database\migrar.ps1')) 'Las migraciones fallaron'
Ok 'Base de datos al día'

# ---------------------------------------------------------------------
Paso '5/8 Compilación'
$sha = (git rev-parse --short HEAD 2>$null)
if (-not $sha) { $sha = 'local' }
$env:GIT_SHA = $sha
$env:NODE_OPTIONS = '--max-old-space-size=2048'
# Tailwind 4 usa paquetes que solo existen como módulos ES (magic-string 1.x): Node 20.19+ los carga
# con require() de forma estable. En versiones anteriores la compilación de la web falla.
$nv = [version]((node -v).TrimStart('v'))
if ($nv -lt [version]'20.19.0') { Falla "Se requiere Node.js 20.19 o superior (instalado: $nv). Instale node-v20.20.2-x64.msi (ver docs\Despliegue_Windows_IIS.md)" }
Ejecutar 'pnpm' @('--filter', '@sierraflow/contratos', 'build') 'Falló la compilación de contratos'
Ejecutar 'pnpm' @('--filter', '@sierraflow/api', 'build') 'Falló la compilación de la API'
Ejecutar 'pnpm' @('--filter', '@sierraflow/web', 'build') 'Falló la compilación de la web'
Ok 'Compilación lista'

# ---------------------------------------------------------------------
Paso '6/8 Publicación de la web'
# La web se copia a releases\web\<fecha>-<commit>; el servicio usa releases\web\actual (enlace de directorio).
# Mientras se compila, la versión anterior sigue atendiendo. Se conservan las 3 últimas.
#
# node_modules NO se copia: el empaquetado standalone de Next.js omite paquetes en Windows (MODULE_NOT_FOUND) y
# completar con otra copia duplica React ("Cannot read properties of null (reading 'useRef')"). La versión
# publicada usa enlaces (junction) a los node_modules de app: una sola copia, la misma con que se compiló.
$modulosWeb = @('node_modules', 'apps\web\node_modules')
function Quitar-Enlaces([string]$carpeta) {
  # rmdir sobre un junction quita solo el enlace. Remove-Item -Recurse en PowerShell 4 entraría y BORRARÍA
  # el contenido real de app\node_modules: por eso los enlaces se quitan siempre antes de borrar una versión.
  foreach ($m in $modulosWeb) {
    $p = Join-Path $carpeta $m
    if (Test-Path $p) {
      if ((Get-Item $p -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) { cmd /c rmdir "$p" | Out-Null }
    }
  }
}
function Borrar-Version([string]$carpeta) {
  Quitar-Enlaces $carpeta
  Remove-Item $carpeta -Recurse -Force -ErrorAction SilentlyContinue
}
$id  = (Get-Date -Format 'yyyyMMddHHmmss') + "-$sha"
$rel = Join-Path $Releases $id
New-Item -ItemType Directory -Force -Path $rel | Out-Null
$standalone = Join-Path $App 'apps\web\.next\standalone'
if (-not (Test-Path (Join-Path $standalone 'apps\web\server.js'))) { Falla 'No se generó apps\web\.next\standalone (output: standalone)' }
& robocopy $standalone $rel /E /XD node_modules /NFL /NDL /NJH /NJS /NP | Out-Null
if ($LASTEXITCODE -ge 8) { Falla "robocopy no pudo copiar $standalone" }
$global:LASTEXITCODE = 0
Copiar-Carpeta (Join-Path $App 'apps\web\public') (Join-Path $rel 'apps\web\public')
Copiar-Carpeta (Join-Path $App 'apps\web\.next\static') (Join-Path $rel 'apps\web\.next\static')
foreach ($m in $modulosWeb) {
  $origen = Join-Path $App $m
  if (Test-Path $origen) { cmd /c mklink /J "$(Join-Path $rel $m)" "$origen" | Out-Null }
}
# Comprobación: la copia debe poder cargar Next.js y sus dependencias
$env:NODE_PATH = ''
$salida = & node (Join-Path $PSScriptRoot 'verificar-modulos.cjs') (Join-Path $rel 'apps\web')
if ($LASTEXITCODE -ne 0) { Borrar-Version $rel; Falla "La web publicada no carga: $salida" }
$global:LASTEXITCODE = 0
Ok "$salida"
$actual = Join-Path $Releases 'actual'
$nssmExe = Buscar-Nssm $Nssm
$hayServicioWeb = [bool](Get-Service 'SisProject-Web' -ErrorAction SilentlyContinue)
if ($hayServicioWeb) { & $nssmExe stop SisProject-Web | Out-Null }
if (Test-Path $actual) { cmd /c rmdir "$actual" | Out-Null }
cmd /c mklink /J "$actual" "$rel" | Out-Null
Get-ChildItem $Releases -Directory | Where-Object { $_.Name -ne 'actual' -and $_.Name -ne $id } |
  Sort-Object Name -Descending | Select-Object -Skip 2 | ForEach-Object { Borrar-Version $_.FullName }
Ok "Web publicada en releases\web\$id"

# ---------------------------------------------------------------------
Paso '7/8 Servicio de analítica (Python)'
$venv = Join-Path $App 'services\analitica\.venv'
if (-not (Test-Path (Join-Path $venv 'Scripts\python.exe'))) {
  $py = Buscar-Python
  Ejecutar $py @('-m', 'venv', $venv) 'No se pudo crear el entorno de Python'
}
$pip = Join-Path $venv 'Scripts\python.exe'
Ejecutar $pip @('-m', 'pip', 'install', '-q', '--upgrade', 'pip') 'pip no se pudo actualizar'
Ejecutar $pip @('-m', 'pip', 'install', '-q', '-r', (Join-Path $App 'services\analitica\requirements.txt')) 'No se instalaron las dependencias de Python'
Ok 'Dependencias de Python instaladas'

# ---------------------------------------------------------------------
Paso '8/8 Reinicio y verificación'
# Solo se reinicia y verifica lo que existe: en la primera instalación los servicios aún no están creados
# (los crea instalar.ps1 después de este paso, y él mismo verifica al final).
$pruebas = @()
$cfg = Leer-Env $Config
$urls = @{
  'SisProject-Api'       = @{ n = 'API';       u = "http://127.0.0.1:$($cfg['API_PORT'])/api/salud" }
  'SisProject-Web'       = @{ n = 'Web';       u = "http://127.0.0.1:$($cfg['PORT'])$($cfg['NEXT_PUBLIC_BASE_PATH'])/login" }
  'SisProject-Analitica' = @{ n = 'Analítica'; u = "http://127.0.0.1:$($cfg['PUERTO_ANALITICA'])/salud" }
}
foreach ($s in @('SisProject-Api', 'SisProject-Web', 'SisProject-Analitica')) {
  if (Get-Service $s -ErrorAction SilentlyContinue) { & $nssmExe restart $s | Out-Null; Ok "$s reiniciado"; $pruebas += $urls[$s] }
  else { Aviso "$s no está instalado todavía (lo crea instalar.ps1)" }
}
$logs = Join-Path $Base 'logs'
$fallas = 0
foreach ($p in $pruebas) {
  if (Esperar-Url $p.u 90) { Ok "$($p.n)  $($p.u)" } else { Aviso "$($p.n) no responde: $($p.u) (revise $logs)"; $fallas++ }
}
$min = [int]((Get-Date) - $inicio).TotalMinutes
if ($fallas) { Falla "Despliegue terminado con $fallas servicio(s) sin responder ($min min)" }
Write-Host ""
Write-Host "SisProject desplegado en $min min -> $($cfg['WEB_URL'])" -ForegroundColor Green
