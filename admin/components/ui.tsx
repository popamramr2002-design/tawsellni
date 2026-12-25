'use client';

import type { ReactNode } from 'react';
import { EmptyState, ErrorState, Metric, PageHeader, SkeletonTable } from '@/components/kit';
import { dateTime as formatDateTime } from '@/lib/format';

/**
 * The older pages were written against this small set of helpers. They now
 * render the same components as the newer pages, so a page built in Step 4 and
 * a page built in Step 12 share one header, one card, one badge and one set of
 * states instead of looking like two products.
 */

export function PageHead({
  title,
  subtitle,
  actions,
  meta,
}: {
  title: string;
  subtitle?: string;
  actions?: ReactNode;
  meta?: ReactNode;
}) {
  return <PageHeader title={title} subtitle={subtitle} actions={actions} meta={meta} />;
}

export function Stat({ label, value, hint }: { label: string; value: string | number; hint?: string }) {
  return <Metric label={label} value={value} hint={hint} />;
}

export function Notice({ tone, children }: { tone?: 'ok' | 'error' | 'warn'; children: ReactNode }) {
  // One body, not a row of children: `.alert` is a flex container, so a notice
  // built from a <strong>, some text and two <code> elements was laid out as
  // four columns and every one of them was squeezed to a few characters wide.
  return (
    <div className={`alert ${tone ?? ''}`}>
      <div className="alert-body">{children}</div>
    </div>
  );
}

export function Badge({
  tone,
  children,
}: {
  tone?: 'ok' | 'warn' | 'danger' | 'neutral' | 'info';
  children: ReactNode;
}) {
  return <span className={`badge ${tone ?? ''}`}>{children}</span>;
}

/** An empty list, with room for the action that fills it. */
export function Empty({
  children,
  title,
  icon,
  action,
}: {
  children?: ReactNode;
  title?: string;
  icon?: string;
  action?: ReactNode;
}) {
  return (
    <EmptyState
      title={title ?? 'لا يوجد شيء هنا بعد'}
      message={typeof children === 'string' ? children : undefined}
      icon={icon}
      action={action ?? (typeof children === 'string' ? undefined : children)}
    />
  );
}

/** The loading state every list shows while its rows are on the way. */
export function Loading({ rows = 4, cols = 4 }: { rows?: number; cols?: number }) {
  return <SkeletonTable rows={rows} cols={cols} />;
}

export function ErrorNote({ message, onRetry }: { message: string; onRetry?: () => void }) {
  return <ErrorState message={message} onRetry={onRetry} />;
}

export { money } from '@/lib/format';

/** One date formatter for the whole panel: lib/format.ts owns the shape. */
export const date = (value: string | null | undefined): string => formatDateTime(value);
