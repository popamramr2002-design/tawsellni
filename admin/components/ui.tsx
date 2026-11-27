'use client';

import type { ReactNode } from 'react';

export function PageHead({ title, subtitle }: { title: string; subtitle?: string }) {
  return (
    <div className="page-head">
      <div>
        <h1>{title}</h1>
        {subtitle ? <p>{subtitle}</p> : null}
      </div>
    </div>
  );
}

export function Stat({ label, value, hint }: { label: string; value: string | number; hint?: string }) {
  return (
    <div className="card">
      <div className="stat-label">{label}</div>
      <div className="stat-value">{value}</div>
      {hint ? <div className="stat-label">{hint}</div> : null}
    </div>
  );
}

export function Notice({ tone, children }: { tone?: 'ok' | 'error' | 'warn'; children: ReactNode }) {
  return <div className={`alert ${tone ?? ''}`}>{children}</div>;
}

export function Badge({ tone, children }: { tone?: 'ok' | 'warn' | 'danger'; children: ReactNode }) {
  return <span className={`badge ${tone ?? ''}`}>{children}</span>;
}

export function Empty({ children }: { children: ReactNode }) {
  return <div style={{ padding: 24, textAlign: 'center', color: 'var(--muted)', fontSize: 13 }}>{children}</div>;
}

export const money = (value: number | null | undefined): string =>
  `${Number(value ?? 0).toLocaleString('ar-EG', { maximumFractionDigits: 2 })} ج.م`;

export const date = (value: string | null | undefined): string =>
  value ? new Date(value).toLocaleString('ar-EG', { dateStyle: 'short', timeStyle: 'short' }) : '—';
