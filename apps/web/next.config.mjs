// Configuración en JavaScript (.mjs) y no en TypeScript: Next.js la carga con import() nativo,
// sin transpilarla a CommonJS. En Node 20.18 (Windows Server 2012 R2) el next.config.ts fallaba
// con «Maximum call stack size exceeded» al cargarse.
import { randomUUID } from 'node:crypto';
import { resolve } from 'node:path';
import withSerwistInit from '@serwist/next';

// Usa también el .env de la raíz del monorepo (Next ya carga apps/web/.env.local si existe)
try {
  process.loadEnvFile(resolve(process.cwd(), '../../.env'));
} catch {
  /* sin .env en la raíz */
}

// SisProject vive en la subruta /PortalSisProject del sitio de IIS (appsintranet.esculapiosis.com)
const BASE_PATH = (process.env.NEXT_PUBLIC_BASE_PATH ?? '/PortalSisProject').replace(/\/+$/, '');

// Service Worker (Offline-First). Desactivado en `next dev`: pruébalo con `pnpm preview`.
const withSerwist = withSerwistInit({
  swSrc: 'src/app/sw.ts',
  swDest: 'public/sw.js',
  // swUrl y scope: @serwist/next les antepone basePath solo (→ /PortalSisProject/sw.js con alcance /PortalSisProject/)
  disable: process.env.NODE_ENV === 'development',
  // La página /offline es estática: se precarga para servirla cuando no hay red ni copia en caché
  additionalPrecacheEntries: [{ url: `${BASE_PATH}/offline`, revision: process.env.GIT_SHA ?? randomUUID() }],
  cacheOnNavigation: false,
  reloadOnOnline: false, // no recargar: se perderían formularios a medio llenar; el motor sincroniza solo
});

/** @type {import('next').NextConfig} */
const config = {
  basePath: BASE_PATH,
  output: 'standalone',
  outputFileTracingRoot: resolve(process.cwd(), '../../'),
  reactStrictMode: true,
  transpilePackages: ['@sierraflow/contratos'],
  poweredByHeader: false,
  // Sin gzip en Node: IIS (ARR) reescribe cabeceras de las respuestas y no puede hacerlo sobre contenido comprimido
  compress: false,
  async headers() {
    // El SW siempre debe revalidarse para que las actualizaciones lleguen enseguida
    return [{ source: '/sw.js', headers: [{ key: 'Cache-Control', value: 'no-cache, no-store, must-revalidate' }] }];
  },
  async rewrites() {
    // Desarrollo: /api/* que no resuelva Next.js (Auth.js vive en /api/auth) se envía a la API NestJS.
    // Producción: lo resuelve IIS (URL Rewrite + ARR) antes de llegar aquí.
    const api = process.env.API_URL_INTERNA ?? 'http://127.0.0.1:4000/api';
    const analitica = process.env.ANALITICA_URL_INTERNA ?? 'http://127.0.0.1:8000';
    return {
      beforeFiles: [],
      afterFiles: [],
      fallback: [
        { source: '/api/:ruta*', destination: `${api}/:ruta*` },
        { source: '/analitica/:ruta*', destination: `${analitica}/:ruta*` },
      ],
    };
  },
};

export default withSerwist(config);
