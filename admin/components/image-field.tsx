'use client';

import Image from 'next/image';
import { useRef, useState } from 'react';
import { requireClient } from '@/lib/settings';
import { MAX_UPLOAD_BYTES, removePublicImage, uploadPublicImage, validateImage, type UploadBucket } from '@/lib/upload';
import { Field, ghostCls, cx } from './kit';

/**
 * Image picker with a local preview, a 2 MB / image-only guard, and an upload to
 * one of the public storage buckets. The stored value is the public URL.
 */
export function ImageField({
  bucket,
  value,
  onChange,
  label,
  hint,
  prefix,
  square,
}: {
  bucket: UploadBucket;
  value: string | null;
  onChange: (url: string | null) => void;
  label: string;
  hint?: string;
  prefix?: string;
  square?: boolean;
}) {
  const inputRef = useRef<HTMLInputElement>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [localPreview, setLocalPreview] = useState<string | null>(null);

  const pick = async (file: File | undefined) => {
    if (!file) return;
    setError(null);
    const problem = validateImage(file);
    if (problem) {
      setError(problem);
      return;
    }
    const previewUrl = URL.createObjectURL(file);
    setLocalPreview(previewUrl);
    setBusy(true);
    try {
      const sb = requireClient();
      const url = await uploadPublicImage(sb, bucket, file, prefix ?? bucket);
      onChange(url);
    } catch (err) {
      setError(err instanceof Error ? err.message : 'تعذّر رفع الصورة.');
      setLocalPreview(null);
    } finally {
      setBusy(false);
      if (inputRef.current) inputRef.current.value = '';
    }
  };

  const clear = async () => {
    const previous = value;
    onChange(null);
    setLocalPreview(null);
    try {
      const sb = requireClient();
      await removePublicImage(sb, bucket, previous);
    } catch {
      // Removing the object is best-effort; the row no longer references it.
    }
  };

  const shown = localPreview ?? value ?? null;

  return (
    <Field label={label} hint={hint ?? `صورة واحدة، حد أقصى ${MAX_UPLOAD_BYTES / 1024 / 1024} ميجابايت`} error={error ?? undefined}>
      <div className="flex flex-wrap items-start gap-3">
        <div
          className={cx(
            'relative overflow-hidden rounded-xl border border-dashed border-line bg-[var(--surface-2)]',
            square ? 'h-24 w-24' : 'h-24 w-40',
          )}
        >
          {shown ? (
            <Image src={shown} alt={label} fill sizes="160px" className="object-cover" unoptimized />
          ) : (
            <span className="flex h-full items-center justify-center text-2xl text-muted" aria-hidden>
              🖼
            </span>
          )}
          {busy ? (
            <span className="absolute inset-0 flex items-center justify-center bg-black/60 text-[11px] text-white">
              جارٍ الرفع…
            </span>
          ) : null}
        </div>
        <div className="flex flex-col gap-2">
          <input
            ref={inputRef}
            type="file"
            accept="image/*"
            className="hidden"
            aria-label={`${label} — اختيار ملف`}
            onChange={(e) => void pick(e.target.files?.[0])}
          />
          <button type="button" className={ghostCls} onClick={() => inputRef.current?.click()} disabled={busy}>
            اختيار صورة
          </button>
          {shown ? (
            <button type="button" className={ghostCls} onClick={() => void clear()} disabled={busy}>
              إزالة
            </button>
          ) : null}
          <span className="text-[11px] text-muted">PNG أو JPG أو WebP — تُرفع إلى {bucket}</span>
        </div>
      </div>
    </Field>
  );
}
