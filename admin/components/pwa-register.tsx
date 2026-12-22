'use client';

import { useEffect } from 'react';
import { APP_SCOPE, SERVICE_WORKER_PATH } from '@/lib/pwa';

/**
 * Registers the service worker that makes the panel installable.
 *
 * Registration is what Chrome's "Add to Home screen" flow requires: without a
 * worker that answers a fetch for the scope, the install offer never appears and
 * the home-screen shortcut opens as a plain bookmark. Nothing here touches the
 * page — the worker only caches the shell and shows an offline page.
 *
 * Skipped in development so `npm run dev` is never served a cached build.
 */
export default function PwaRegister() {
  useEffect(() => {
    if (process.env.NODE_ENV !== 'production') return;
    if (typeof navigator === 'undefined' || !('serviceWorker' in navigator)) return;

    const register = () => {
      void navigator.serviceWorker.register(SERVICE_WORKER_PATH, { scope: APP_SCOPE }).catch((error) => {
        // A failed registration must never break the panel; it only means the
        // browser will offer a shortcut instead of a full install.
        console.warn('[pwa] service worker registration failed', error);
      });
    };

    if (document.readyState === 'complete') {
      register();
      return;
    }
    window.addEventListener('load', register, { once: true });
    return () => window.removeEventListener('load', register);
  }, []);

  return null;
}
