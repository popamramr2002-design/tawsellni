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
    <html lang="ar" dir="rtl">
      <body>
        <ToastProvider>
          <AdminShell>{children}</AdminShell>
        </ToastProvider>
      </body>
    </html>
  );
}
