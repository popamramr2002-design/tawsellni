'use client';

import { createContext, useCallback, useContext, useMemo, useState, type ReactNode } from 'react';

type Tone = 'ok' | 'error' | 'info';
export type ToastItem = { id: number; tone: Tone; text: string };

type Api = {
  push: (text: string, tone?: Tone) => void;
  success: (text: string) => void;
  error: (text: string) => void;
};

const ToastContext = createContext<Api | null>(null);

let nextId = 1;

/** Bottom-left toast stack used by every mutation in the dashboard. */
export function ToastProvider({ children }: { children: ReactNode }) {
  const [items, setItems] = useState<ToastItem[]>([]);

  const remove = useCallback((id: number) => {
    setItems((current) => current.filter((item) => item.id !== id));
  }, []);

  const push = useCallback(
    (text: string, tone: Tone = 'info') => {
      const id = nextId++;
      setItems((current) => [...current.slice(-3), { id, tone, text }]);
      window.setTimeout(() => remove(id), 4200);
    },
    [remove],
  );

  const api = useMemo<Api>(
    () => ({
      push,
      success: (text: string) => push(text, 'ok'),
      error: (text: string) => push(text, 'error'),
    }),
    [push],
  );

  return (
    <ToastContext.Provider value={api}>
      {children}
      <div className="toast-stack" role="region" aria-label="التنبيهات">
        {items.map((item) => (
          <div
            key={item.id}
            role="status"
            className={`toast toast-in ${item.tone}`}
            onClick={() => remove(item.id)}
          >
            {item.text}
          </div>
        ))}
      </div>
    </ToastContext.Provider>
  );
}

/** No-op fallback so a page rendered without the provider (tests) still works. */
const NOOP: Api = { push: () => {}, success: () => {}, error: () => {} };

export function useToast(): Api {
  return useContext(ToastContext) ?? NOOP;
}
