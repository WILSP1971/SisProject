'use client';

import Link from 'next/link';
import { Lock } from 'lucide-react';
import { Vacio } from '@/componentes/ui/primitivos';
import { useUsuario } from './proveedores';
import { veAsignacion, veUsuarios } from './perfil';

const PERMISOS = {
  usuarios: {
    puede: veUsuarios,
    titulo: 'Usuarios y equipos no disponible para tu rol',
    texto: 'Los usuarios, roles y equipos los gestiona el administrador de la aplicación.',
  },
  asignacion: {
    puede: veAsignacion,
    titulo: 'Asignación no disponible para tu rol',
    texto: 'La asignación de ingenieros la realiza el líder técnico o el administrador.',
  },
} as const;

/**
 * Protege una pantalla según el rol aunque se entre por la dirección directa (el menú ya la oculta).
 * Recibe una clave y no una función, para poder usarse desde páginas del servidor.
 */
export function GuardaRol({ permiso, children }: { permiso: keyof typeof PERMISOS; children: React.ReactNode }) {
  const { rolesVista } = useUsuario();
  const p = PERMISOS[permiso];
  if (p.puede(rolesVista)) return <>{children}</>;
  return (
    <Vacio icono={<Lock className="size-8" />} titulo={p.titulo} texto={p.texto}
      accion={<Link href="/dashboard" className="text-sm text-primario hover:underline">Volver al dashboard</Link>} />
  );
}
