# =====================================================================
# SisProject · instalación inicial en Windows Server 2012 R2 + IIS
#
# Requisitos ya instalados: Node.js 20+, npm, Python 3, PostgreSQL 16, NSSM, IIS con
# URL Rewrite 2.1 y Application Request Routing (ARR) 3.0. Ver docs\Despliegue_Windows_IIS.md
#
#   cd C:\SisProject\app
#   powershell -ExecutionPolicy Bypass -File deploy\windows\instalar.ps1 -Sitio "AppInternasGrupoCampbell" -CorreoAdmin "tu@correo.com"
#
# Se puede volver a ejecutar sin riesgo: conserva el .env (claves), la base de datos y los servicios.
# =====================================================================
param(
  [Parameter(Mandatory = $true)][string]$Sitio,            # nombre del sitio de IIS que publica appsintranet.esculapiosis.com
  [string]$Dominio      = 'appsintranet.esculapiosis.com',
  [string]$Ruta         = '/PortalSisProject',
  [string]$CorreoAdmin  = '',
  [string]$Base         = '',                # por defecto: la carpeta que contiene app (p. ej. E:\App\PortalSisProject)
  [string]$Nssm         = '',
  [string]$PgServidor   = '127.0.0.1',
  [int]$PgPuerto        = 5432,
  [string]$BaseDatos    = 'sisproject',
  [int]$PuertoWeb       = 3010,
  [int]$PuertoApi       = 4010,
  [int]$PuertoAnalitica = 8010
)
# Cualquier error detiene el script con código 1 (PowerShell 4 con -File no siempre lo hace solo)
trap { Write-Host "   XX  $_" -ForegroundColor Red; exit 1 }
. (Join-Path $PSScriptRoot 'comun.ps1')
Exigir-Administrador

$App    = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
if (-not $Base) { $Base = Split-Path $App -Parent }
if ($App.Contains(' ') -or $Base.Contains(' ')) { Falla "Use carpetas sin espacios (por ejemplo C:\SisProject\app). Actual: $App" }
$Config = Join-Path $Base 'config'
$EnvArc = Join-Path $Config '.env'
$Logs   = Join-Path $Base 'logs'
$IisDir = Join-Path $Base 'iis'
Write-Host "SisProject · instalación en $env:COMPUTERNAME para https://$Dominio$Ruta" -ForegroundColor Cyan
Write-Host "  Código: $App   ·   Configuración: $EnvArc"

# ---------------------------------------------------------------------
Paso '1/7 Requisitos'
$nodeV = (node -v) 2>$null
if (-not $nodeV) { Falla 'Node.js no está instalado' }
if ([version]$nodeV.TrimStart('v') -lt [version]'20.19.0') { Falla "Se requiere Node.js 20.19 o superior (instalado: $nodeV). Instale node-v20.20.2-x64.msi desde https://nodejs.org/dist/v20.20.2/" }
Ok "Node.js $nodeV"
$psql = Buscar-Psql; Ok "psql: $psql"
$nssmExe = Buscar-Nssm $Nssm; Ok "NSSM: $nssmExe"
$py = Buscar-Python; Ok "Python: $py"
$inetsrv = Join-Path $env:windir 'System32\inetsrv'
# Se consulta la lista de módulos registrados en IIS: ARR instala su DLL en
# "C:\Program Files\IIS\Application Request Routing", no en inetsrv.
$modulos = (& (Join-Path $inetsrv 'appcmd.exe') list config -section:system.webServer/globalModules) -join "`n"
if ($modulos -notmatch 'RewriteModule')             { Falla 'Falta el módulo URL Rewrite 2.1 de IIS (instálelo y vuelva a ejecutar)' }
if ($modulos -notmatch 'ApplicationRequestRouting') { Falla 'Falta Application Request Routing (ARR) 3.0 de IIS (instálelo y vuelva a ejecutar)' }
Ok 'IIS con URL Rewrite y ARR'
foreach ($d in @($Config, $Logs, $IisDir, (Join-Path $Base 'releases\web'))) { New-Item -ItemType Directory -Force -Path $d | Out-Null }

# ---------------------------------------------------------------------
Paso '2/7 Secretos y archivo .env'
if (Test-Path $EnvArc) {
  Ok "Ya existe ${EnvArc}: se conserva (no se regeneran claves)"
} else {
  # Claves aleatorias y par RS256 para los JWT de la API (con Node, sin depender de openssl)
  $gen = node -e "const c=require('crypto');const h=()=>c.randomBytes(18).toString('hex');const k=c.generateKeyPairSync('rsa',{modulusLength:2048,publicKeyEncoding:{type:'spki',format:'pem'},privateKeyEncoding:{type:'pkcs8',format:'pem'}});const u=s=>s.trim().replace(/\r?\n/g,'\\n');process.stdout.write([h(),h(),h(),c.randomBytes(32).toString('base64'),u(k.privateKey),u(k.publicKey)].join('|'))"
  $v = $gen.Split('|')
  if ($v.Count -ne 6) { Falla 'No se pudieron generar las claves' }
  $url = "https://$Dominio$Ruta"
  $texto = @"
# =====================================================================
# SisProject · producción (Windows/IIS) · generado por instalar.ps1 el $(Get-Date -Format 'yyyy-MM-dd')
# Tras editar este archivo: powershell -ExecutionPolicy Bypass -File $App\deploy\windows\desplegar.ps1 -SinGit
# =====================================================================
NODE_ENV=production
WEB_URL=$url

# --- PostgreSQL ($PgServidor`:$PgPuerto, base $BaseDatos) ---
DATABASE_URL_OWNER=postgres://sierraflow_owner:$($v[0])@$PgServidor`:$PgPuerto/$BaseDatos
DATABASE_URL=postgres://sierraflow_app:$($v[1])@$PgServidor`:$PgPuerto/$BaseDatos
DATABASE_URL_ANALITICA=postgres://sierraflow_analitica:$($v[2])@$PgServidor`:$PgPuerto/$BaseDatos

# --- Web (Next.js / Auth.js) en la subruta $Ruta ---
# true = modo demo (sin inicio de sesión real). Cambie a false cuando configure Google.
NEXT_PUBLIC_MODO_DEMO=true
NEXT_PUBLIC_BASE_PATH=$Ruta
NEXT_PUBLIC_API_URL=$Ruta/api
NEXT_PUBLIC_ANALITICA_URL=$Ruta/analitica
AUTH_SECRET=$($v[3])
AUTH_URL=$url/api/auth
AUTH_TRUST_HOST=true
AUTH_GOOGLE_ID=
AUTH_GOOGLE_SECRET=
API_URL_INTERNA=http://127.0.0.1:$PuertoApi/api
PORT=$PuertoWeb
HOSTNAME=127.0.0.1

# --- API (NestJS) ---
API_PORT=$PuertoApi
JWT_EMISOR=$url
JWT_AUDIENCIA=sisproject-api
JWT_CLAVE_PRIVADA=$($v[4])
JWT_CLAVE_PUBLICA=$($v[5])
# Solo correos de este dominio pueden entrar con Google (vacío = cualquiera)
DOMINIO_PERMITIDO=
# Reciben rol ADMIN/DIRECTOR/LIDER (separados por coma)
ADMIN_EMAILS=$CorreoAdmin
DEPARTAMENTO_POR_DEFECTO=TI

# --- Intranet (ApiCampbell): servidores de conexión y empresas ---
INTRANET_API_URL=https://appsintranet.esculapiosis.com/ApiCampbell/api
INTRANET_API_KEY=
INTRANET_USUARIO=vfranco
INTRANET_CLAVE=1508
# false = se puede entrar sin servidor de conexión (temporal, si la intranet no responde)
INTRANET_OBLIGATORIA=true

# --- Analítica (Python) ---
PUERTO_ANALITICA=$PuertoAnalitica
ANALITICA_URL_INTERNA=http://127.0.0.1:$PuertoAnalitica
ANALITICA_ROOT_PATH=$Ruta/analitica

# --- Correo SMTP para notificaciones (SMTP_HOST vacío = correo desactivado) ---
SMTP_HOST=
SMTP_PUERTO=587
SMTP_USUARIO=
SMTP_CLAVE=
SMTP_REMITENTE=
"@
  Escribir-Utf8 $EnvArc $texto
  Ok "Generado $EnvArc con claves aleatorias (BD, AUTH_SECRET, JWT RS256)"
  Aviso 'Complete INTRANET_API_KEY en el .env (cabecera x-api-key de ApiCampbell)'
}
# Solo administradores y SYSTEM (cuenta de los servicios) pueden leer el .env
# (SID: funciona igual en Windows en español o en inglés)
& icacls $Config /inheritance:r /grant:r '*S-1-5-32-544:(OI)(CI)F' '*S-1-5-18:(OI)(CI)F' | Out-Null
$cfg = Leer-Env $EnvArc

# ---------------------------------------------------------------------
Paso '3/7 PostgreSQL: roles y base de datos'
function Clave-De([string]$u) { if ($u -match '^postgres://[^:]+:([^@]+)@') { return $Matches[1] } else { return '' } }
$seguro = Read-Host 'Clave del usuario postgres' -AsSecureString
$env:PGPASSWORD = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($seguro))
$env:PGCLIENTENCODING = 'UTF8'
function Psql-Admin([string]$bd, [string]$sql) {
  $r = & psql -h $PgServidor -p $PgPuerto -U postgres -d $bd -v ON_ERROR_STOP=1 -tAc $sql
  if ($LASTEXITCODE -ne 0) { Falla "Error en PostgreSQL: $sql" }
  return $r
}
try {
  Psql-Admin 'postgres' 'SELECT 1' | Out-Null
  $claveOwner = Clave-De $cfg['DATABASE_URL_OWNER']
  if ((Psql-Admin 'postgres' "SELECT 1 FROM pg_roles WHERE rolname='sierraflow_owner'") -ne '1') {
    Psql-Admin 'postgres' "CREATE ROLE sierraflow_owner LOGIN PASSWORD '$claveOwner'" | Out-Null
  } else {
    Psql-Admin 'postgres' "ALTER ROLE sierraflow_owner PASSWORD '$claveOwner'" | Out-Null
  }
  if ((Psql-Admin 'postgres' "SELECT 1 FROM pg_database WHERE datname='$BaseDatos'") -ne '1') {
    Psql-Admin 'postgres' "CREATE DATABASE $BaseDatos OWNER sierraflow_owner ENCODING 'UTF8' TEMPLATE template0" | Out-Null
    Ok "Base de datos $BaseDatos creada"
  } else { Ok "Base de datos $BaseDatos ya existe" }

  # Migraciones con el rol dueño
  $env:DATABASE_URL_OWNER = $cfg['DATABASE_URL_OWNER']
  $env:PGPASSWORD = $claveOwner
  Ejecutar 'powershell' @('-ExecutionPolicy', 'Bypass', '-File', (Join-Path $App 'database\migrar.ps1')) 'Las migraciones fallaron'

  # Roles de la aplicación con mínimos privilegios
  $env:PGPASSWORD = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($seguro))
  & psql -h $PgServidor -p $PgPuerto -U postgres -d $BaseDatos -q -v ON_ERROR_STOP=1 `
    -v "clave_app=$(Clave-De $cfg['DATABASE_URL'])" -v "clave_analitica=$(Clave-De $cfg['DATABASE_URL_ANALITICA'])" `
    -f (Join-Path $App 'database\seguridad\roles_seguridad.sql')
  if ($LASTEXITCODE -ne 0) { Falla 'No se pudieron crear los roles de la aplicación' }
  Ok 'Roles sierraflow_app y sierraflow_analitica con mínimos privilegios'
} finally {
  Remove-Item Env:\PGPASSWORD -ErrorAction SilentlyContinue
}

# ---------------------------------------------------------------------
Paso '4/7 Compilación y publicación (desplegar.ps1)'
Ejecutar 'powershell' @('-ExecutionPolicy', 'Bypass', '-File', (Join-Path $PSScriptRoot 'desplegar.ps1'), '-SinGit', '-Base', $Base, '-Nssm', $nssmExe) 'El despliegue falló'

# ---------------------------------------------------------------------
Paso '5/7 Servicios de Windows (NSSM)'
$node = (Get-Command node).Path
$lanzador = Join-Path $PSScriptRoot 'lanzador.cjs'
$pgServicio = Get-Service 'postgresql*' -ErrorAction SilentlyContinue | Select-Object -First 1
$servicios = @(
  @{ n = 'SisProject-Api';       d = 'SisProject · API (NestJS)';          cwd = (Join-Path $App 'apps\api');                       exe = 'node'; args = 'dist\main.js' },
  @{ n = 'SisProject-Web';       d = 'SisProject · Web (Next.js)';         cwd = (Join-Path $Base 'releases\web\actual\apps\web'); exe = 'node'; args = 'server.js' },
  @{ n = 'SisProject-Analitica'; d = 'SisProject · Analítica (FastAPI)';   cwd = (Join-Path $App 'services\analitica');
     exe = (Join-Path $App 'services\analitica\.venv\Scripts\python.exe'); args = "-m uvicorn app.main:app --host 127.0.0.1 --port $PuertoAnalitica" }
)
foreach ($s in $servicios) {
  if (-not (Get-Service $s.n -ErrorAction SilentlyContinue)) {
    & $nssmExe install $s.n $node | Out-Null
  }
  & $nssmExe set $s.n Application $node | Out-Null
  # Rutas sin espacios (C:\SisProject\...): así NSSM no necesita comillas en los parámetros
  & $nssmExe set $s.n AppParameters "$lanzador $EnvArc $($s.cwd) $($s.exe) $($s.args)" | Out-Null
  & $nssmExe set $s.n AppDirectory $s.cwd | Out-Null
  & $nssmExe set $s.n DisplayName $s.d | Out-Null
  & $nssmExe set $s.n Start SERVICE_AUTO_START | Out-Null
  & $nssmExe set $s.n AppStdout (Join-Path $Logs "$($s.n).log") | Out-Null
  & $nssmExe set $s.n AppStderr (Join-Path $Logs "$($s.n).log") | Out-Null
  & $nssmExe set $s.n AppRotateFiles 1 | Out-Null
  & $nssmExe set $s.n AppRotateOnline 1 | Out-Null
  & $nssmExe set $s.n AppRotateBytes 10485760 | Out-Null
  & $nssmExe set $s.n AppExit Default Restart | Out-Null
  & $nssmExe set $s.n AppRestartDelay 5000 | Out-Null
  if ($pgServicio) { & $nssmExe set $s.n DependOnService $pgServicio.Name | Out-Null }
  & $nssmExe restart $s.n | Out-Null
  Ok "$($s.n) instalado e iniciado"
}

# ---------------------------------------------------------------------
Paso '6/7 IIS: aplicación /PortalSisProject como proxy inverso'
$appcmd = Join-Path $inetsrv 'appcmd.exe'
# ARR como proxy: conserva el Host, sin búfer (tiempo real) y con tiempo de espera amplio
& $appcmd set config -section:system.webServer/proxy /enabled:"True" /preserveHostHeader:"True" /reverseRewriteHostInResponseHeaders:"False" /responseBufferLimit:"0" /timeout:"00:05:00" /commit:apphost | Out-Null
# Variables que el web.config puede fijar (X-Forwarded-Proto / X-Forwarded-Host)
foreach ($var in @('HTTP_X_FORWARDED_PROTO', 'HTTP_X_FORWARDED_HOST')) {
  $ya = & $appcmd list config -section:system.webServer/rewrite/allowedServerVariables
  if (-not ($ya -match $var)) {
    & $appcmd set config -section:system.webServer/rewrite/allowedServerVariables /+"[name='$var']" /commit:apphost | Out-Null
  }
}
Copy-Item (Join-Path $PSScriptRoot 'web.config') (Join-Path $IisDir 'web.config') -Force
# El web.config usa los puertos por defecto: se ajustan si se eligieron otros
$wc = [IO.File]::ReadAllText((Join-Path $IisDir 'web.config'))
$wc = $wc.Replace('127.0.0.1:3010', "127.0.0.1:$PuertoWeb").Replace('127.0.0.1:4010', "127.0.0.1:$PuertoApi").Replace('127.0.0.1:8010', "127.0.0.1:$PuertoAnalitica")
$wc = $wc.Replace('(3010|4010|8010)', "($PuertoWeb|$PuertoApi|$PuertoAnalitica)").Replace('/PortalSisProject/', "$Ruta/")
Escribir-Utf8 (Join-Path $IisDir 'web.config') $wc

Import-Module WebAdministration
if (-not (Test-Path "IIS:\Sites\$Sitio")) { Falla "No existe el sitio de IIS '$Sitio'. Use -Sitio con el nombre exacto (Administrador de IIS > Sitios)." }
$pool = 'SisProject'
if (-not (Test-Path "IIS:\AppPools\$pool")) {
  New-WebAppPool -Name $pool | Out-Null
  Set-ItemProperty "IIS:\AppPools\$pool" -Name managedRuntimeVersion -Value ''   # sin .NET: solo proxy
}
$nombreApp = $Ruta.TrimStart('/')
if (-not (Get-WebApplication -Site $Sitio -Name $nombreApp)) {
  New-WebApplication -Site $Sitio -Name $nombreApp -PhysicalPath $IisDir -ApplicationPool $pool | Out-Null
  Ok "Aplicación $Ruta creada en el sitio $Sitio"
} else {
  Set-ItemProperty "IIS:\Sites\$Sitio\$nombreApp" -Name physicalPath -Value $IisDir
  Ok "Aplicación $Ruta ya existe (actualizada)"
}

# ---------------------------------------------------------------------
Paso '7/7 Verificación pública'
$publica = "https://$Dominio$Ruta/api/salud"
if (Esperar-Url $publica 30) { Ok "IIS → API: $publica" } else { Aviso "No responde $publica (revise el certificado HTTPS del sitio y los registros en $Logs)" }

Write-Host ""
Write-Host "SisProject instalado -> https://$Dominio$Ruta" -ForegroundColor Green
Write-Host "  Configuración:  $EnvArc  (modo demo activo hasta configurar Google)"
Write-Host "  Actualizar:     powershell -ExecutionPolicy Bypass -File $App\deploy\windows\desplegar.ps1"
Write-Host "  Registros:      $Logs"
Write-Host "  Servicios:      SisProject-Web, SisProject-Api, SisProject-Analitica (services.msc)"
