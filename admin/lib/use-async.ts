'use client';

import { useCallback, useEffect, useRef, useState } from 'react';

export type AsyncResult<T> = {
  data: T | null;
  loading: boolean;
  error: string | null;
  reload: () => void;
  /**
   * Replace the loaded value, or update it from what is loaded now.
   *
   * The updater form exists because of a whole class of panel bug: a control
   * writes a value, the page reloads behind it, and the control keeps rendering
   * the copy it read before the click — so the admin sees his change refused
   * when it actually landed, clicks again, and writes the old value a second
   * time. A control that changes a value must render the value it wrote:
   * `setData((current) => ...)` then `reload()`.
   */
  setData: (value: T | null | ((current: T | null) => T | null)) => void;
};

/**
 * Runs a loader whenever `deps` change and keeps loading/error/data together, so
 * every page can render a skeleton, an error with retry, or the content without
 * repeating the same four `useState` calls.
 */
export function useAsync<T>(loader: () => Promise<T>, deps: unknown[] = []): AsyncResult<T> {
  const [data, setData] = useState<T | null>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [tick, setTick] = useState(0);
  const loaderRef = useRef(loader);
  loaderRef.current = loader;

  const key = JSON.stringify(deps);

  useEffect(() => {
    let alive = true;
    setLoading(true);
    setError(null);
    loaderRef
      .current()
      .then((value) => {
        if (!alive) return;
        setData(value);
        setLoading(false);
      })
      .catch((err: unknown) => {
        if (!alive) return;
        setError(err instanceof Error ? err.message : 'تعذّر تحميل البيانات.');
        setLoading(false);
      });
    return () => {
      alive = false;
    };
  }, [key, tick]);

  const reload = useCallback(() => setTick((n) => n + 1), []);

  const apply = useCallback(
    (value: T | null | ((current: T | null) => T | null)) => {
      setData((current) => (typeof value === 'function' ? (value as (c: T | null) => T | null)(current) : value));
    },
    [],
  );

  return { data, loading, error, reload, setData: apply };
}

/** Calls `run` on an interval; the callback sees the latest closure. */
export function usePolling(run: () => void, intervalMs: number, enabled = true): void {
  const cb = useRef(run);
  cb.current = run;
  useEffect(() => {
    if (!enabled) return undefined;
    const id = window.setInterval(() => cb.current(), intervalMs);
    return () => window.clearInterval(id);
  }, [intervalMs, enabled]);
}

/** Debounces a text input so search boxes do not refetch on every keystroke. */
export function useDebounced<T>(value: T, delayMs = 250): T {
  const [debounced, setDebounced] = useState(value);
  useEffect(() => {
    const id = window.setTimeout(() => setDebounced(value), delayMs);
    return () => window.clearTimeout(id);
  }, [value, delayMs]);
  return debounced;
}
