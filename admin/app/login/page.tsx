'use client';

import { useEffect } from 'react';
import { useRouter } from 'next/navigation';

/**
 * The dashboard renders an inline sign-in gate in AdminShell; this route exists so a
 * bookmark to /login never dead-ends.
 */
export default function LoginPage() {
  const router = useRouter();
  useEffect(() => {
    router.replace('/');
  }, [router]);
  return null;
}
