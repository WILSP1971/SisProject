/**
 * SisProject · comprueba que la web publicada (releases\web\<versión>\apps\web) puede cargar sus módulos.
 *
 *   node verificar-modulos.cjs <carpeta apps\web publicada>
 *
 * Resuelve igual que lo hará server.js (incluido NODE_PATH, que fija el lanzador). Escribe en la salida
 * estándar y termina con código 1 si falta alguno: así PowerShell 4 no lo trata como error del sistema.
 */
'use strict';
const path = require('path');
const { createRequire } = require('module');

const carpeta = path.resolve(process.argv[2] || '.');
const req = createRequire(path.join(carpeta, 'server.js'));
const modulos = ['next/dist/server/next.js', 'next/dist/server/require-hook.js', 'styled-jsx/package.json', 'react', 'react-dom'];
const faltan = [];
for (const m of modulos) {
  try { req.resolve(m); } catch { faltan.push(m); }
}
if (faltan.length) {
  console.log(`Faltan módulos: ${faltan.join(', ')} (NODE_PATH=${process.env.NODE_PATH || '(vacío)'})`);
  process.exit(1);
}
console.log('Módulos de la web: OK');
