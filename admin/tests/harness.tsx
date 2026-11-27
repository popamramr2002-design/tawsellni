import { render, type RenderResult } from '@testing-library/react';
import type { ReactElement } from 'react';
import { ToastProvider } from '@/components/toast';
import type { createSupabaseMock } from './mock-supabase';

type Mock = ReturnType<typeof createSupabaseMock>;

declare global {
  // eslint-disable-next-line no-var
  var __supabaseMock: Mock | undefined;
}

/** Registers the mock the `vi.mock('@/lib/supabase')` factory reads. */
export function useSupabaseMock(mock: Mock): Mock {
  globalThis.__supabaseMock = mock;
  return mock;
}

export function currentMock(): Mock {
  if (!globalThis.__supabaseMock) throw new Error('Supabase mock not installed');
  return globalThis.__supabaseMock;
}

/** Pages expect the toast provider that layout.tsx mounts in production. */
export function renderPage(ui: ReactElement): RenderResult {
  return render(<ToastProvider>{ui}</ToastProvider>);
}

export const flush = () => new Promise((resolve) => setTimeout(resolve, 0));
