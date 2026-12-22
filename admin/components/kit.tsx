'use client';

import Link from 'next/link';
import { useEffect, type ReactNode } from 'react';

/* Tailwind building blocks. Pages stay free of inline styles. */

export const cx = (...parts: Array<string | false | null | undefined>): string =>
  parts.filter(Boolean).join(' ');

export const cardCls = 'rounded-2xl border border-line bg-surface p-4 shadow-card';
export const inputCls =
  'w-full rounded-xl border border-line bg-[#0d1626] px-3 py-2 text-sm text-ink outline-none transition focus:border-brand focus:ring-2 focus:ring-brand/20';
export const btnCls =
  'inline-flex items-center justify-center gap-1.5 rounded-xl bg-brand px-3.5 py-2 text-sm font-semibold text-white shadow-sm transition hover:bg-brandDark hover:shadow disabled:opacity-50 disabled:shadow-none';
export const ghostCls =
  'inline-flex items-center justify-center gap-1.5 rounded-xl border border-line bg-transparent px-3.5 py-2 text-sm font-semibold text-ink transition hover:border-brand/60 hover:bg-brand/5 disabled:opacity-50';
export const dangerCls =
  'inline-flex items-center justify-center gap-1.5 rounded-lg bg-danger px-3.5 py-2 text-sm font-semibold text-[#1b0b0c] transition hover:brightness-95 disabled:opacity-50';
export const tableCls = 'w-full border-collapse text-right text-[13px]';
export const thCls = 'whitespace-nowrap px-2 py-2.5 text-xs font-semibold text-muted';
export const tdCls = 'px-2 py-2.5 align-middle text-ink';

export function PageHeader({
  title,
  subtitle,
  actions,
}: {
  title: string;
  subtitle?: string;
  actions?: ReactNode;
}) {
  return (
    <header className="mb-5 flex flex-wrap items-end justify-between gap-3 border-b border-line/70 pb-4">
      <div>
        <h1 className="m-0 text-[26px] font-bold leading-tight text-ink">{title}</h1>
        {subtitle ? <p className="m-0 mt-1.5 max-w-3xl text-[13px] leading-relaxed text-muted">{subtitle}</p> : null}
      </div>
      {actions ? <div className="flex flex-wrap items-center gap-2">{actions}</div> : null}
    </header>
  );
}

export function Panel({
  title,
  description,
  actions,
  children,
  className,
}: {
  title?: string;
  description?: string;
  actions?: ReactNode;
  children: ReactNode;
  className?: string;
}) {
  return (
    <section className={cx(cardCls, className)}>
      {title || actions ? (
        <div className="mb-3 flex flex-wrap items-start justify-between gap-2 border-b border-line/60 pb-3">
          <div>
            {title ? <h2 className="m-0 text-[15px] font-bold text-ink">{title}</h2> : null}
            {description ? <p className="m-0 mt-1 text-[11.5px] text-muted">{description}</p> : null}
          </div>
          {actions ? <div className="flex flex-wrap items-center gap-2">{actions}</div> : null}
        </div>
      ) : null}
      {children}
    </section>
  );
}

export function Field({
  label,
  hint,
  error,
  children,
  className,
}: {
  label: string;
  hint?: string;
  error?: string;
  children: ReactNode;
  className?: string;
}) {
  return (
    <label className={cx('flex flex-col gap-1.5', className)}>
      <span className="text-xs font-semibold text-muted">{label}</span>
      {children}
      {error ? <span className="text-xs text-danger">{error}</span> : null}
      {!error && hint ? <span className="text-[11px] text-muted">{hint}</span> : null}
    </label>
  );
}

export function Toggle({
  checked,
  onChange,
  label,
  hint,
  disabled,
  testId,
}: {
  checked: boolean;
  onChange: (next: boolean) => void;
  label: string;
  hint?: string;
  disabled?: boolean;
  testId?: string;
}) {
  return (
    <label
      data-testid={testId}
      className="flex cursor-pointer items-start gap-3 rounded-xl border border-line bg-surface2/60 px-3 py-2.5"
    >
      <button
        type="button"
        role="switch"
        aria-checked={checked}
        aria-label={label}
        disabled={disabled}
        onClick={() => onChange(!checked)}
        className={cx(
          // A 44x44 hit box around a 36x20 track: on the OTP page this switch is
          // the first thing he touches, one-handed, on a phone.
          'mt-0.5 flex h-11 min-h-[44px] w-11 min-w-[44px] flex-none items-center justify-center rounded-xl transition',
          disabled && 'opacity-50',
        )}
      >
        <span
          className={cx(
            'flex h-5 w-9 items-center rounded-full border transition',
            checked ? 'justify-start border-brand bg-brand' : 'justify-end border-line bg-[#0d1626]',
          )}
        >
          <span className="mx-0.5 block h-3.5 w-3.5 rounded-full bg-white transition" />
        </span>
      </button>
      <span className="flex flex-col">
        <span className="text-[13px] font-semibold text-ink">{label}</span>
        {hint ? <span className="text-[11px] leading-relaxed text-muted">{hint}</span> : null}
      </span>
    </label>
  );
}

export function Badge({
  children,
  tone = 'info',
}: {
  children: ReactNode;
  tone?: 'info' | 'ok' | 'warn' | 'danger' | 'neutral';
}) {
  return (
    <span className={cx('badge', `badge-${tone}`)}>
      {children}
    </span>
  );
}

export function Skeleton({ className }: { className?: string }) {
  return <div className={cx('animate-pulse rounded-lg bg-line/60', className ?? 'h-4 w-full')} />;
}

export function SkeletonTable({ rows = 5, cols = 5 }: { rows?: number; cols?: number }) {
  return (
    <div className="flex flex-col gap-2" aria-busy="true" aria-label="جارٍ التحميل">
      {Array.from({ length: rows }).map((_, row) => (
        <div key={row} className="flex gap-2">
          {Array.from({ length: cols }).map((__, col) => (
            <Skeleton key={col} className="h-5 flex-1" />
          ))}
        </div>
      ))}
    </div>
  );
}

export function EmptyState({
  title,
  message,
  action,
  icon = '🗂',
}: {
  title: string;
  message?: string;
  action?: ReactNode;
  icon?: string;
}) {
  return (
    <div className="flex flex-col items-center gap-2 rounded-xl border border-dashed border-line px-6 py-10 text-center">
      <span className="text-2xl" aria-hidden>
        {icon}
      </span>
      <p className="m-0 text-sm font-semibold text-ink">{title}</p>
      {message ? <p className="m-0 max-w-md text-xs text-muted">{message}</p> : null}
      {action ? <div className="mt-1">{action}</div> : null}
    </div>
  );
}

export function ErrorState({ message, onRetry }: { message: string; onRetry?: () => void }) {
  return (
    <div className="rounded-xl border border-danger/40 bg-[#33161c]/60 px-4 py-3 text-sm text-[#ffb3b8]">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <span>{message}</span>
        {onRetry ? (
          <button type="button" className={ghostCls} onClick={onRetry}>
            إعادة المحاولة
          </button>
        ) : null}
      </div>
    </div>
  );
}

export type TabItem = { id: string; label: string; count?: number };

export function Tabs({
  items,
  active,
  onChange,
}: {
  items: TabItem[];
  active: string;
  onChange: (id: string) => void;
}) {
  return (
    <div role="tablist" className="mb-3 flex flex-wrap gap-1 rounded-xl border border-line bg-surface2/50 p-1">
      {items.map((item) => (
        <button
          key={item.id}
          role="tab"
          type="button"
          aria-selected={active === item.id}
          onClick={() => onChange(item.id)}
          className={cx(
            'rounded-lg px-3 py-1.5 text-[12.5px] font-semibold transition',
            active === item.id
              ? 'bg-brand text-white shadow-sm'
              : 'bg-transparent text-muted hover:bg-surface hover:text-ink',
          )}
        >
          {item.label}
          {item.count != null ? <span className="mr-1.5 opacity-80">({item.count})</span> : null}
        </button>
      ))}
    </div>
  );
}

export function Modal({
  open,
  title,
  onClose,
  children,
  footer,
  width = 'max-w-2xl',
}: {
  open: boolean;
  title: string;
  onClose: () => void;
  children: ReactNode;
  footer?: ReactNode;
  width?: string;
}) {
  useEffect(() => {
    if (!open) return undefined;
    const onKey = (event: KeyboardEvent) => {
      if (event.key === 'Escape') onClose();
    };
    document.addEventListener('keydown', onKey);
    return () => document.removeEventListener('keydown', onKey);
  }, [open, onClose]);

  if (!open) return null;

  return (
    <div className="fixed inset-0 z-50 flex items-start justify-center overflow-y-auto bg-black/60 p-4 pt-10">
      <div
        className="absolute inset-0"
        aria-hidden
        onClick={onClose}
      />
      <div
        role="dialog"
        aria-modal="true"
        aria-label={title}
        className={cx('relative w-full rounded-2xl border border-line bg-surface p-5 shadow-card', width)}
      >
        <div className="mb-3 flex items-start justify-between gap-3">
          <h2 className="m-0 text-base font-bold text-ink">{title}</h2>
          <button type="button" className={ghostCls} onClick={onClose} aria-label="إغلاق">
            ✕
          </button>
        </div>
        <div className="max-h-[70vh] overflow-y-auto pl-1">{children}</div>
        {footer ? <div className="mt-4 flex flex-wrap justify-end gap-2">{footer}</div> : null}
      </div>
    </div>
  );
}

export function Metric({ label, value, hint }: { label: string; value: ReactNode; hint?: string }) {
  return (
    <div className={cardCls}>
      <div className="text-xs text-muted">{label}</div>
      <div className="mt-1 text-xl font-bold text-ink">{value}</div>
      {hint ? <div className="text-[11px] text-muted">{hint}</div> : null}
    </div>
  );
}

/** A short amber line for a control the app does not read yet. */
export function NotWired({ children }: { children: ReactNode }) {
  return (
    <p className="m-0 mt-2 rounded-lg border border-warn/40 bg-warn/10 px-3 py-2 text-[11.5px] leading-relaxed text-[#ffcf7a]">
      {children}
    </p>
  );
}

export function BackLink({ href, label }: { href: string; label: string }) {
  return (
    <Link href={href} className="text-xs font-semibold text-muted hover:text-brand">
      ← {label}
    </Link>
  );
}
