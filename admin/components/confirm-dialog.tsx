'use client';

import type { ReactNode } from 'react';
import { Modal, btnCls, ghostCls, cx } from './kit';

export function ConfirmDialog({
  open,
  title,
  message,
  children,
  confirmLabel = 'تأكيد',
  cancelLabel = 'إلغاء',
  tone = 'danger',
  busy,
  onConfirm,
  onCancel,
}: {
  open: boolean;
  title: string;
  message?: ReactNode;
  children?: ReactNode;
  confirmLabel?: string;
  cancelLabel?: string;
  tone?: 'danger' | 'primary';
  busy?: boolean;
  onConfirm: () => void;
  onCancel: () => void;
}) {
  return (
    <Modal
      open={open}
      title={title}
      onClose={onCancel}
      width="max-w-md"
      footer={
        <>
          <button type="button" className={ghostCls} onClick={onCancel} disabled={busy}>
            {cancelLabel}
          </button>
          <button
            type="button"
            className={cx(tone === 'danger' ? 'rounded-sm bg-danger px-3.5 py-2 text-sm font-semibold text-[var(--on-danger)]' : btnCls)}
            onClick={onConfirm}
            disabled={busy}
          >
            {busy ? 'جارٍ التنفيذ…' : confirmLabel}
          </button>
        </>
      }
    >
      <div className="text-sm text-muted">{message}</div>
      {children}
    </Modal>
  );
}
