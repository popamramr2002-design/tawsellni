'use client';

import { useEffect } from 'react';
import { useRouter } from 'next/navigation';
import { EmptyState } from '@/components/kit';

// «ملخص الشهر» انتقل جوّه «التقارير» (العمولات وأرباح الكباتن). الصفحة دي باقية
// كتحويلة بس عشان أي لينك قديم أو إشارة مرجعية ما تبقاش صفحة بيضاء.
export default function FinancePage() {
  const router = useRouter();

  useEffect(() => {
    router.replace('/reports');
  }, [router]);

  return (
    <EmptyState
      icon="↪️"
      title="ملخص الشهر بقى جوّه التقارير"
      message="العمولات وأرباح الكباتن في تبويب «التقارير»، على نفس الفترة اللي تختارها هناك."
    />
  );
}
