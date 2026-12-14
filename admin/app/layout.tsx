import type { Metadata } from 'next';
import type { ReactNode } from 'react';
import './globals.css';
import AdminShell from '@/components/AdminShell';
import { ToastProvider } from '@/components/toast';

export const metadata: Metadata = {
  title: 'توصّلني — لوحة التحكم',
  description: 'إدارة توصّلني: الخدمات، التسعير، المركبات، المناطق، المدارس، المستخدمون والطلبات',
};

export default function RootLayout({ children }: { children: ReactNode }) {
  return (
    // Browser extensions (for example Grammarly) add attributes to html/body after render.
    // suppressHydrationWarning stops React from reporting these extra attributes.
    <html lang="ar" dir="rtl" suppressHydrationWarning>
      <head>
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
      </body>
    </html>
  );
}
