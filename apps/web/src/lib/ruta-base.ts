/**
 * SisProject se publica en una subruta del sitio de IIS: https://appsintranet.esculapiosis.com/PortalSisProject
 * (next.config → basePath). Next.js agrega la subruta sola en <Link>, router y redirect();
 * conBase() es para lo demás: fetch, <img>, location.assign, Auth.js y metadatos.
 */
export const BASE_PATH = (process.env.NEXT_PUBLIC_BASE_PATH ?? '/PortalSisProject').replace(/\/+$/, '');
export const conBase = (ruta: string) => `${BASE_PATH}${ruta.startsWith('/') ? ruta : `/${ruta}`}`;
