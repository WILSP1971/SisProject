import type { Metadata, Viewport } from 'next';
import { Inter } from 'next/font/google';
import './globals.css';
import { conBase } from '@/lib/ruta-base';

const inter = Inter({ subsets: ['latin'], variable: '--fuente-inter', display: 'swap' });

export const metadata: Metadata = {
  title: { default: 'SisProject', template: '%s · SisProject' },
  description: 'Gestión y Dirección de Proyectos — SisProject',
  manifest: conBase('/manifest.webmanifest'),
  icons: {
    icon: [
      { url: conBase('/iconos/favicon-32.png'), sizes: '32x32', type: 'image/png' },
      { url: conBase('/iconos/icono-192.png'), sizes: '192x192', type: 'image/png' },
    ],
    apple: conBase('/iconos/apple-touch-icon.png'),
  },
};

export const viewport: Viewport = { themeColor: '#08161d' };

export default function LayoutRaiz({ children }: { children: React.ReactNode }) {
  return (
    <html lang="es" className={inter.variable}>
      <body className="min-h-dvh font-sans">{children}</body>
    </html>
  );
}
