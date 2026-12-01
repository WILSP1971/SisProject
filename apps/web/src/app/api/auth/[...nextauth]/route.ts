import { NextRequest } from 'next/server';
import { handlers } from '@/auth';
import { BASE_PATH } from '@/lib/ruta-base';

/**
 * Auth.js deduce la acción (signin, callback/google, session…) de la ruta de la petición y espera
 * encontrar su basePath completo: /PortalSisProject/api/auth/…  En los route handlers, Next.js entrega
 * la URL SIN la subruta (/api/auth/callback/google), Auth.js no la reconoce y responde "Bad request.".
 * Aquí se le devuelve la subruta antes de pasarle la petición.
 */
function conSubruta(req: NextRequest): NextRequest {
  // nextUrl.href es lo que lee Auth.js (reqWithEnvURL), así que se corrige esa misma URL
  const url = new URL(req.nextUrl.href);
  if (!BASE_PATH || url.pathname === BASE_PATH || url.pathname.startsWith(`${BASE_PATH}/`)) return req;
  url.pathname = `${BASE_PATH}${url.pathname}`;
  return new NextRequest(url, req);
}

export const GET = (req: NextRequest) => handlers.GET(conSubruta(req));
export const POST = (req: NextRequest) => handlers.POST(conSubruta(req));
