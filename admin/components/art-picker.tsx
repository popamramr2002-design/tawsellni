'use client';

import { useRef, useState } from 'react';
import catalog from '../../shared/service_art_catalog.json';
import { Field, Modal, btnCls, cx, ghostCls, inputCls } from '@/components/kit';
import { getSupabase } from '@/lib/supabase';
import { validateImage } from '@/lib/upload';

/**
 * The picture of a thing, edited on the thing.
 *
 * There is no «مظهر الخدمات» screen: the image box on a service card and on a
 * class row is itself the button, and this dialog is what it opens. The row it
 * writes is `app_settings.service_art`, keyed exactly as the app looks it up
 * (`<service code>` for a card, `<scope>:<class>` for a class), so nothing here
 * invents a key.
 */

export type Art = { image: string; icon: string };

type CatalogIcon = { name: string; label: string; glyph: string };
const ICONS: CatalogIcon[] = (catalog as { icons: CatalogIcon[] }).icons;

const CHOICES: { value: string; label: string; glyph: string }[] = [
  { value: '', label: 'بدون أيقونة — الرسم الافتراضي', glyph: '🎨' },
  ...ICONS.map((icon) => ({ value: icon.name, label: icon.label, glyph: icon.glyph })),
];

export const emptyArt = (): Art => ({ image: '', icon: '' });

/** The tile the app draws: the uploaded image wins, the icon is the fallback. */
export function ArtTile({ art, size = 'sm' }: { art: Art; size?: 'sm' | 'lg' }) {
  const glyph = CHOICES.find((choice) => choice.value === art.icon)?.glyph ?? '';
  return (
    <span className={cx('art-tile', size === 'lg' ? 'art-tile-lg' : 'art-tile-sm')} aria-hidden>
      {art.image ? (
        // eslint-disable-next-line @next/next/no-img-element
        <img src={art.image} alt="" />
      ) : glyph ? (
        <span>{glyph}</span>
      ) : (
        <svg className="art-tile-empty" viewBox="0 0 24 24" aria-hidden>
          <path d="M4 16l4-4 3 3 4-5 5 6" />
          <path d="M4 5h16v14H4z" />
        </svg>
      )}
    </span>
  );
}

export function ArtPicker({
  open,
  title,
  subtitle,
  value,
  onClose,
  onSave,
}: {
  open: boolean;
  title: string;
  subtitle?: string;
  value: Art;
  onClose: () => void;
  onSave: (next: Art) => Promise<void> | void;
}) {
  const [draft, setDraft] = useState<Art>(value);
  const [uploading, setUploading] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);
  const fileInput = useRef<HTMLInputElement | null>(null);

  // Reopening for another row must show that row's art, not the last draft.
  const [seen, setSeen] = useState(value);
  if (open && seen !== value) {
    setSeen(value);
    setDraft(value);
    setError(null);
  }

  const upload = async (file: File) => {
    const problem = validateImage(file);
    if (problem) {
      setError(problem);
      return;
    }
    const sb = getSupabase();
    if (!sb) {
      setError('إعدادات Supabase غير مهيّأة.');
      return;
    }
    setUploading(true);
    setError(null);
    const ext = (file.name.split('.').pop() ?? 'png').toLowerCase();
    const path = `art/${Date.now()}-${Math.random().toString(36).slice(2, 8)}.${ext}`;
    const { error: uploadError } = await sb.storage
      .from('service-art')
      .upload(path, file, { upsert: true, contentType: file.type || 'image/png' });
    setUploading(false);
    if (uploadError) {
      setError(`تعذّر رفع الصورة: ${uploadError.message}`);
      return;
    }
    const { data } = sb.storage.from('service-art').getPublicUrl(path);
    setDraft((prev) => ({ ...prev, image: data.publicUrl }));
  };

  const save = async () => {
    const image = draft.image.trim();
    if (image && !/^https?:\/\//.test(image)) {
      setError('رابط الصورة لازم يبدأ بـ http:// أو https://، أو ارفع الصورة من الزر.');
      return;
    }
    setSaving(true);
    setError(null);
    try {
      await onSave({ image, icon: draft.icon.trim() });
      onClose();
    } catch (err) {
      setError(err instanceof Error ? err.message : 'تعذّر الحفظ.');
    } finally {
      setSaving(false);
    }
  };

  return (
    <Modal
      open={open}
      title={title}
      subtitle={subtitle}
      onClose={onClose}
      width="max-w-lg"
      footer={
        <>
          <button type="button" className={ghostCls} onClick={onClose} disabled={saving}>
            إلغاء
          </button>
          <button type="button" className={btnCls} onClick={() => void save()} disabled={saving || uploading}>
            {saving ? 'جارٍ الحفظ…' : 'حفظ الصورة'}
          </button>
        </>
      }
    >
      <div className="flex flex-col gap-3">
        {error ? <p className="m-0 text-2xs text-danger">{error}</p> : null}

        <div className="flex items-center gap-3">
          <ArtTile art={draft} size="lg" />
          <div className="flex flex-col gap-1">
            <button
              type="button"
              className={ghostCls}
              disabled={uploading}
              onClick={() => fileInput.current?.click()}
            >
              {uploading ? 'جارٍ الرفع…' : draft.image ? 'تغيير الصورة' : 'رفع صورة'}
            </button>
            {draft.image ? (
              <button type="button" className={ghostCls} onClick={() => setDraft((prev) => ({ ...prev, image: '' }))}>
                إزالة الصورة
              </button>
            ) : null}
          </div>
          <input
            ref={fileInput}
            type="file"
            accept="image/png,image/jpeg,image/webp"
            hidden
            onChange={(event) => {
              const file = event.target.files?.[0];
              if (file) void upload(file);
              event.target.value = '';
            }}
          />
        </div>

        <Field label="أو رابط صورة" hint="لو الصورة مرفوعة على مكان تاني. لازم تبدأ بـ https://">
          <input
            className={inputCls}
            dir="ltr"
            placeholder="https://…"
            value={draft.image}
            onChange={(event) => setDraft((prev) => ({ ...prev, image: event.target.value }))}
          />
        </Field>

        <Field label="الأيقونة" hint="تُستخدم لما مفيش صورة.">
          <select
            className={inputCls}
            value={draft.icon}
            onChange={(event) => setDraft((prev) => ({ ...prev, icon: event.target.value }))}
          >
            {CHOICES.map((choice) => (
              <option key={choice.value || 'none'} value={choice.value}>
                {choice.glyph} {choice.label}
              </option>
            ))}
          </select>
        </Field>

        <p className="m-0 text-2xs text-muted">
          الصورة بتظهر في تطبيق الراكب على البطاقة دي بالظبط. مفيش هنا أي مفتاح لإظهار أو إخفاء الخدمة.
        </p>
      </div>
    </Modal>
  );
}
