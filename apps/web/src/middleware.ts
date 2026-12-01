import { NextResponse } from 'next/server';
import { auth } from '@/auth';
import { BASE_PATH } from '@/lib/ruta-base';

const MODO_DEMO = process.env.NEXT_PUBLIC_MODO_DEMO === 'true';

/** Protege las rutas privadas: sin sesión → /login (en modo demo no se exige sesión). */
export default MODO_DEMO
  ? () => NextResponse.next()
  : auth((req) => {
      if (!req.auth) {
        // Auth.js entrega una petición nueva cuyo nextUrl ya no sabe del basePath: su pathname trae la
        // subruta (/PortalSisProject/dashboard) y un redirect con clone() la perdería (→ /login, 404 en IIS).
        // Por eso la ruta se arma a mano y la redirección es relativa al dominio (sirve detrás de IIS).
        const ruta = req.nextUrl.pathname;
        const volver = BASE_PATH && (ruta === BASE_PATH || ruta.startsWith(`${BASE_PATH}/`)) ? ruta.slice(BASE_PATH.length) || '/' : ruta;
        const destino = `${BASE_PATH}/login?volver=${encodeURIComponent(volver + req.nextUrl.search)}`;
        return new NextResponse(null, { status: 307, headers: { Location: destino } });
      }
    });

export const config = {
  matcher: ['/((?!login|offline|api/auth|_next/static|_next/image|manifest.webmanifest|icono.svg|iconos|sw.js|swe-worker|favicon.ico).*)'],
};
