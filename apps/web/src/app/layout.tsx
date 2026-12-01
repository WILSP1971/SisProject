import type { Metadata, Viewport } from 'next';
import { Inter } from 'next/font/google';
import './globals.css';
import { conBase } from '@/lib/ruta-base';

const inter = Inter({ subsets: ['latin'], variable: '--fuente-inter', display: 'swap' });

export const metadata: Metadata = {
  title: { default: 'SisProject', template: '%s · SisProject' },
  description: 'Gestión y Dirección de Proyectos — SisProject',
  manifest: conBase('/manifest.webmanifest'),
  icons: { icon: conBase('/icono.svg'), apple: conBase('/iconos/apple-touch-icon.png') },
};

export const viewport: Viewport = { themeColor: '#08161d' };

export default function LayoutRaiz({ children }: { children: React.ReactNode }) {
  return (
    <html lang="es" className={inter.variable}>
      <body className="min-h-dvh font-sans">{children}</body>
    </html>
  );
}
