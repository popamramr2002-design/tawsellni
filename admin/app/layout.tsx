import type { Metadata, Viewport } from 'next';
import type { ReactNode } from 'react';
import './globals.css';
// Colours live in one file: swapping the palette is a theme.css edit, nothing else.
import './theme.css';
import AdminShell from '@/components/AdminShell';
import PwaRegister from '@/components/pwa-register';
import { ToastProvider } from '@/components/toast';
import { MANIFEST_PATH, iconPath } from '@/lib/pwa';

export const metadata: Metadata = {
  title: 'عمهم إدارة',
  description: 'إدارة عمهم: الخدمات، التسعير، المركبات، المناطق، المدارس، المستخدمون والطلبات',
  applicationName: 'عمهم',
  // The manifest is generated for this build's base path by scripts/generate-pwa.mjs.
  manifest: MANIFEST_PATH,
  icons: {
    icon: [
      { url: iconPath('icon-192.png'), sizes: '192x192', type: 'image/png' },
      { url: iconPath('icon-512.png'), sizes: '512x512', type: 'image/png' },
    ],
    // iOS ignores the manifest icons and reads this one.
    apple: [{ url: iconPath('apple-touch-icon.png'), sizes: '180x180', type: 'image/png' }],
  },
  // iOS: run from the home screen with no Safari chrome above the page.
  appleWebApp: {
    capable: true,
    title: 'عمهم',
    statusBarStyle: 'default',
  },
  // Phone numbers in the OTP cards are tap targets, not something to linkify.
  formatDetection: { telephone: false, email: false, address: false },
};

export const viewport: Viewport = {
  width: 'device-width',
  initialScale: 1,
  // Lets the page paint under the status bar and gesture area when installed;
  // globals.css pads those areas back with env(safe-area-inset-*).
  viewportFit: 'cover',
  // Only the pre-hydration status bar colour; AdminShell re-reads --brand once
  // the app is up, so the palette still lives in app/theme.css alone.
  themeColor: '#9b2f00',
  colorScheme: 'light dark',
};

export default function RootLayout({ children }: { children: ReactNode }) {
  return (
    // Browser extensions (for example Grammarly) add attributes to html/body after render.
    // suppressHydrationWarning stops React from reporting these extra attributes.
    <html lang="ar" dir="rtl" data-theme-id="mocha" suppressHydrationWarning>
      <head>
        {/* iOS only reads this exact name; Next emits `mobile-web-app-capable`
            for the manifest-era browsers, not this one. */}
        <meta name="apple-mobile-web-app-capable" content="yes" />
        <link rel="preconnect" href="https://fonts.googleapis.com" />
        <link rel="preconnect" href="https://fonts.gstatic.com" crossOrigin="anonymous" />
        <link
          rel="stylesheet"
          href="https://fonts.googleapis.com/css2?family=Changa:wght@600;700&family=Cairo:wght@400;500;600;700&family=IBM+Plex+Mono:wght@500&display=swap"
        />
      </head>
      <body suppressHydrationWarning>
        <ToastProvider>
          <AdminShell>{children}</AdminShell>
        </ToastProvider>
        <PwaRegister />
      </body>
    </html>
  );
}
