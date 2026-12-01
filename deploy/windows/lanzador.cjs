/**
 * SisProject · lanzador de procesos para los servicios de Windows (NSSM).
 *
 * Carga las variables del archivo de configuración (fuera del repositorio) y ejecuta el proceso
 * indicado con ellas, para que web, API y analítica lean exactamente el mismo .env.
 *
 *   node lanzador.cjs <archivo .env> <directorio de trabajo> <ejecutable> [argumentos...]
 *
 * Ejemplo (lo configura instalar.ps1):
 *   node lanzador.cjs C:\SisProject\config\.env C:\SisProject\app\apps\api node dist\main.js
 *
 * Si el proceso termina, el lanzador termina con el mismo código y NSSM lo reinicia.
 */
'use strict';
const fs = require('fs');
const { spawn } = require('child_process');

const [archivoEnv, cwd, ejecutable, ...args] = process.argv.slice(2);
if (!archivoEnv || !cwd || !ejecutable) {
  console.error('Uso: node lanzador.cjs <archivo .env> <directorio> <ejecutable> [argumentos...]');
  process.exit(2);
}

function leerEnv(ruta) {
  const valores = {};
  const texto = fs.readFileSync(ruta, 'utf8').replace(/^\uFEFF/, ''); // sin BOM de Notepad
  for (const linea of texto.split(/\r?\n/)) {
    const m = linea.match(/^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*?)\s*$/);
    if (!m) continue;
    let v = m[2];
    if ((v.startsWith('"') && v.endsWith('"')) || (v.startsWith("'") && v.endsWith("'"))) v = v.slice(1, -1);
    valores[m[1]] = v;
  }
  return valores;
}

let env;
try {
  // NODE_PATH: node_modules de app (este archivo está en app\deploy\windows). La web publicada en
  // releases\web resuelve ahí los paquetes que el empaquetado standalone de Next.js no copió.
  const nodePath = require('path').resolve(__dirname, '..', '..', 'node_modules');
  env = { ...process.env, ...leerEnv(archivoEnv), SISPROJECT_ENV: archivoEnv, NODE_ENV: 'production', NODE_PATH: nodePath };
} catch (e) {
  console.error(`[lanzador] No se pudo leer ${archivoEnv}: ${e.message}`);
  process.exit(1);
}

// "node" = el mismo Node.js que ejecuta este lanzador (evita rutas con espacios como C:\Program Files\nodejs)
const programa = ejecutable === 'node' ? process.execPath : ejecutable;
// Node 20.17/20.18: require() de módulos ES requiere activarse (en 20.19+ ya viene activo)
const [mayor, menor] = process.versions.node.split('.').map(Number);
const extra = ejecutable === 'node' && mayor === 20 && menor < 19 ? ['--experimental-require-module'] : [];
const hijo = spawn(programa, [...extra, ...args], { cwd, env, stdio: 'inherit', windowsHide: true });
console.log(`[lanzador] ${new Date().toISOString()} iniciado: ${ejecutable} ${args.join(' ')} (pid ${hijo.pid})`);
hijo.on('exit', (codigo, senal) => {
  console.log(`[lanzador] ${new Date().toISOString()} terminó (código ${codigo}${senal ? `, señal ${senal}` : ''})`);
  process.exit(codigo ?? 1);
});
hijo.on('error', (e) => { console.error(`[lanzador] No se pudo iniciar ${ejecutable}: ${e.message}`); process.exit(1); });
for (const s of ['SIGINT', 'SIGTERM', 'SIGBREAK']) process.on(s, () => hijo.kill());
