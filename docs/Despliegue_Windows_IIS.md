# SisProject · Instalación en Windows Server 2012 R2 con IIS

SisProject se publica en **https://appsintranet.esculapiosis.com/PortalSisProject**, en el mismo sitio de IIS
que ya sirve `ApiCampbell`. IIS solo hace de **proxy inverso**: la aplicación corre como tres servicios
de Windows (con NSSM) que escuchan únicamente en `127.0.0.1`.

| Componente | Servicio de Windows | Puerto interno | Ruta pública |
|---|---|---|---|
| Web (Next.js) | `SisProject-Web` | 127.0.0.1:3010 | `/PortalSisProject/…` |
| API (NestJS) | `SisProject-Api` | 127.0.0.1:4010 | `/PortalSisProject/api/…` |
| Analítica (FastAPI) | `SisProject-Analitica` | 127.0.0.1:8010 | `/PortalSisProject/analitica/…` |
| Base de datos | PostgreSQL 16 (ya instalado) · base `sisproject` | 5432 | — |
| Configuración y secretos | `C:\SisProject\config\.env` (fuera del repositorio) | — | — |
| Código | `C:\SisProject\app` | — | — |
| Web publicada | `C:\SisProject\releases\web\actual` | — | — |
| Registros | `C:\SisProject\logs` | — | — |
| Aplicación de IIS | `C:\SisProject\iis\web.config` | — | `/PortalSisProject` |

> Las rutas **no deben tener espacios** (los servicios de NSSM las reciben sin comillas).

---

## Paso 0 · Requisitos del servidor

Ya instalados: **Node.js 20.19 o superior** (recomendado 20.20.2: `https://nodejs.org/dist/v20.20.2/node-v20.20.2-x64.msi`; Tailwind 4 no compila con 20.18 o anterior), npm, **Python 3**, **PostgreSQL 16.4**, **NSSM** e IIS.
Abra **PowerShell como Administrador** y compruebe:

```powershell
node -v                      # v20.x o superior
python --version             # o: py -3 --version
psql --version               # si no aparece, agregue C:\Program Files\PostgreSQL\16\bin al PATH
nssm version                 # si no está en el PATH, use -Nssm "C:\ruta\nssm.exe" al instalar
git --version
```

Módulos de IIS necesarios (instálelos si faltan y reinicie IIS):

- **URL Rewrite 2.1** — https://www.iis.net/downloads/microsoft/url-rewrite
- **Application Request Routing (ARR) 3.0** — https://www.iis.net/downloads/microsoft/application-request-routing

El instalador verifica que los módulos `RewriteModule` y `ApplicationRequestRouting` estén registrados en IIS y habilita el proxy de ARR.

## Paso 1 · Descargar el código

```powershell
mkdir C:\SisProject
cd C:\SisProject
git clone https://<TOKEN>@github.com/<organizacion>/SisProject.git app
```

## Paso 2 · Ejecutar el instalador

Necesita el **nombre del sitio de IIS** que publica `appsintranet.esculapiosis.com`
(Administrador de IIS → Sitios) y la **clave del usuario `postgres`** (la pedirá el script).

```powershell
cd C:\SisProject\app
powershell -ExecutionPolicy Bypass -File deploy\windows\instalar.ps1 -Sitio "NOMBRE_DEL_SITIO" -CorreoAdmin "tu@correo.com"
```

Recorre 7 pasos:

1. Verifica Node 20.19+, psql, NSSM, Python, URL Rewrite y ARR
2. Genera `C:\SisProject\config\.env` con claves aleatorias (BD, `AUTH_SECRET`, par RS256 de los JWT); solo Administradores y SYSTEM pueden leerlo
3. PostgreSQL: rol `sierraflow_owner`, base `sisproject`, migraciones y roles de la aplicación
4. Compila y publica (`desplegar.ps1`)
5. Crea los servicios `SisProject-Api`, `SisProject-Web` y `SisProject-Analitica` (inicio automático, reinicio si fallan, registros rotados de 10 MB)
6. IIS: habilita el proxy de ARR, crea el grupo de aplicaciones `SisProject` (sin .NET) y la aplicación `/PortalSisProject` en el sitio indicado
7. Comprueba `https://appsintranet.esculapiosis.com/PortalSisProject/api/salud`

Se puede volver a ejecutar sin riesgo: conserva el `.env`, la base de datos y los servicios.

Parámetros opcionales: `-Base C:\SisProject`, `-Nssm "C:\nssm\win64\nssm.exe"`, `-PgPuerto 5432`,
`-BaseDatos sisproject`, `-PuertoWeb 3010`, `-PuertoApi 4010`, `-PuertoAnalitica 8010`, `-Ruta /PortalSisProject`.

## Paso 3 · Completar la configuración

```powershell
notepad C:\SisProject\config\.env
```

| Variable | Qué poner |
|---|---|
| `INTRANET_API_KEY` | La cabecera `x-api-key` de ApiCampbell (servidores de conexión y empresas) |
| `INTRANET_API_URL` | Por defecto `https://appsintranet.esculapiosis.com/ApiCampbell/api`. Si desde el propio servidor no resuelve, use `http://localhost/ApiCampbell/api` |
| `INTRANET_USUARIO` / `INTRANET_CLAVE` | Usuario de prueba para `obtener-empresas` (provisional: `vfranco` / `1508`) |
| `INTRANET_OBLIGATORIA` | `true`: sin servidor de conexión no se entra. `false` (temporal): se entra aunque la intranet no responda |
| `AUTH_GOOGLE_ID` / `AUTH_GOOGLE_SECRET` | Credenciales OAuth de Google (Paso 4) |
| `ADMIN_EMAILS` | Correos que reciben los roles de administración |
| `NEXT_PUBLIC_MODO_DEMO` | `false` cuando Google esté configurado |
| `SMTP_*` | Correo de notificaciones (vacío = desactivado) |

Aplique los cambios (recompila, porque `NEXT_PUBLIC_*` se fija al compilar):

```powershell
cd C:\SisProject\app
powershell -ExecutionPolicy Bypass -File deploy\windows\desplegar.ps1 -SinGit
```

## Paso 4 · Inicio de sesión con Google

En Google Cloud Console → *APIs y servicios → Credenciales → ID de cliente OAuth (aplicación web)*:

- **Orígenes de JavaScript autorizados:** `https://appsintranet.esculapiosis.com`
- **URI de redireccionamiento autorizado:** `https://appsintranet.esculapiosis.com/PortalSisProject/api/auth/callback/google`

Copie el ID y el secreto a `AUTH_GOOGLE_ID` y `AUTH_GOOGLE_SECRET`, ponga `NEXT_PUBLIC_MODO_DEMO=false`
y ejecute `desplegar.ps1 -SinGit`.

## Paso 5 · Publicar actualizaciones

En su PC: `git push`. En el servidor (PowerShell como Administrador):

```powershell
cd C:\SisProject\app
powershell -ExecutionPolicy Bypass -File deploy\windows\desplegar.ps1
```

Trae lo último de git, instala dependencias, aplica migraciones nuevas, compila, publica la web en
`releases\web\<fecha>-<commit>` (conserva las 3 últimas), reinicia los servicios y verifica que respondan.

---

## Cómo funciona el proxy de IIS (`C:\SisProject\iis\web.config`)

| Petición | Se envía a |
|---|---|
| `/PortalSisProject/api/auth/*` | Web `127.0.0.1:3010/PortalSisProject/api/auth/*` (Auth.js) |
| `/PortalSisProject/api/*` | API `127.0.0.1:4010/api/*` |
| `/PortalSisProject/analitica/*` | Analítica `127.0.0.1:8010/*` |
| `/PortalSisProject/*` | Web `127.0.0.1:3010/PortalSisProject/*` |

- La web se compila con `basePath=/PortalSisProject`: todos sus enlaces, archivos y el Service Worker usan esa subruta.
- ARR queda con `preserveHostHeader=true` y `responseBufferLimit=0` (necesario para el tiempo real por SSE).
- La compresión de IIS está desactivada en `/PortalSisProject`: Next.js y la API entregan el contenido tal cual.
- `ApiCampbell` y lo demás del sitio no se modifican: la aplicación `/PortalSisProject` tiene su propio `web.config`.

## Operación diaria

| Tarea | Comando |
|---|---|
| Estado de los servicios | `Get-Service SisProject-*` |
| Reiniciar uno | `nssm restart SisProject-Api` (o `-Web`, `-Analitica`) |
| Registros | `Get-Content C:\SisProject\logs\SisProject-Api.log -Tail 50 -Wait` |
| Salud | `Invoke-WebRequest -UseBasicParsing http://127.0.0.1:4010/api/salud` |
| Copia de la base | `pg_dump -U postgres -Fc sisproject -f "C:\SisProject\backup\sisproject_$(Get-Date -Format yyyyMMdd).dump"` |
| Volver a una versión | `git checkout <commit>` y `desplegar.ps1 -SinGit` |

## Problemas frecuentes

| Síntoma | Causa probable | Solución |
|---|---|---|
| `502.3 Bad Gateway` | Un servicio no arrancó | `Get-Service SisProject-*`; revise `C:\SisProject\logs` |
| `500.52 URL Rewrite` | Contenido comprimido con reglas de salida | Ya se desactivó la compresión en Next (`compress: false`); verifique que el servicio web se haya reiniciado |
| `500.50` al configurar variables | Faltan las variables permitidas | Vuelva a ejecutar `instalar.ps1` (agrega `HTTP_X_FORWARDED_*` a *allowedServerVariables*) |
| Login: `redirect_uri_mismatch` | URI de Google distinta | Debe ser exactamente `https://appsintranet.esculapiosis.com/PortalSisProject/api/auth/callback/google` |
| "No se pudo cargar la lista de servidores" | Falta `INTRANET_API_KEY` o la URL no resuelve desde el servidor | Complete la clave o use `INTRANET_API_URL=http://localhost/ApiCampbell/api` |
| La compilación se detiene con "heap out of memory" | Poca RAM | Cierre procesos o suba `--max-old-space-size` en `desplegar.ps1` |
| Error de enlaces simbólicos (EPERM) al compilar | PowerShell sin permisos de administrador | Ejecute PowerShell como Administrador |
