import { NextResponse } from 'next/server';
import { auth } from '@/auth';

const MODO_DEMO = process.env.NEXT_PUBLIC_MODO_DEMO === 'true';

/** Protege las rutas privadas: sin sesión → /login (en modo demo no se exige sesión). */
export default MODO_DEMO
  ? () => NextResponse.next()
  : auth((req) => {
      if (!req.auth) {
        // clone() conserva la subruta /PortalSisProject (basePath); new URL('/login') la perdería
        const url = req.nextUrl.clone();
        const volver = req.nextUrl.pathname;
        url.pathname = '/login';
        url.search = '';
        url.searchParams.set('volver', volver);
        return NextResponse.redirect(url);
      }
    });

export const config = {
  matcher: ['/((?!login|offline|api/auth|_next/static|_next/image|manifest.webmanifest|icono.svg|iconos|sw.js|swe-worker|favicon.ico).*)'],
};
