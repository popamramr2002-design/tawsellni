'use client';

import { useState, type ReactNode } from 'react';
import { ConfirmDialog } from './confirm-dialog';
import { btnCls, dangerCls, ghostCls, cx } from './kit';

/** Button that owns its confirmation dialog — used for every destructive action. */
export function ConfirmButton({
  label,
  title,
  message,
  confirmLabel = 'تأكيد',
  tone = 'danger',
  onConfirm,
  disabled,
  className,
  children,
}: {
  label: string;
  title?: string;
  message?: ReactNode;
  confirmLabel?: string;
  tone?: 'danger' | 'primary';
  onConfirm: () => void | Promise<void>;
  disabled?: boolean;
  className?: string;
  children?: ReactNode;
}) {
  const [open, setOpen] = useState(false);
  const [busy, setBusy] = useState(false);

  return (
    <>
      <button
        type="button"
        disabled={disabled}
        onClick={() => setOpen(true)}
        className={cx(tone === 'danger' ? dangerCls : btnCls, className)}
      >
        {label}
      </button>
      <ConfirmDialog
        open={open}
        title={title ?? label}
        message={message}
        confirmLabel={confirmLabel}
        tone={tone}
        busy={busy}
        onCancel={() => setOpen(false)}
        onConfirm={async () => {
          setBusy(true);
          try {
            await onConfirm();
            setOpen(false);
          } finally {
            setBusy(false);
          }
        }}
      >
        {children}
      </ConfirmDialog>
    </>
  );
}

export { ConfirmDialog };
export const cancelCls = ghostCls;
