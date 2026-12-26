'use client';

import { useCallback, useEffect, useState, type CSSProperties } from 'react';

import { getSupabase } from '@/lib/supabase';

type OriginalRow = {
  original_path: string;
  lat: number | null;
  lon: number | null;
  taken_at: string | null;
  width: number | null;
  height: number | null;
  bytes: number | null;
  expires_at: string | null;
  purged_at: string | null;
};

type State = { loading: boolean; row: OriginalRow | null; error: string | null };

const muted: CSSProperties = { fontSize: 'var(--fs-2xs)', color: 'var(--muted)', margin: '4px 0 0' };

/**
 * The private original behind one public photo.
 *
 * The public copy is what a customer sees: 1600 px, no metadata. The original
 * is the phone's own file — full size, EXIF intact — and it lives in the private
 * `kitchen-originals` bucket, so the only way to look at it is a short-lived
 * signed URL minted here by an admin. The position the phone recorded is printed
 * next to it, so a reviewer can check the photo was taken at the kitchen without
 * opening anything.
 *
 * A photo uploaded before this existed has no original: that is said plainly
 * instead of being guessed at.
 */
export function PhotoOriginal({ publicUrl }: { publicUrl: string }) {
  const [state, setState] = useState<State>({ loading: true, row: null, error: null });
  const [opening, setOpening] = useState(false);

  useEffect(() => {
    let live = true;
    void (async () => {
      const sb = getSupabase();
      if (!sb) {
        if (live) setState({ loading: false, row: null, error: 'إعدادات Supabase غير مهيّأة.' });
        return;
      }
      const { data, error } = await sb
        .from('photo_originals')
        .select('original_path, lat, lon, taken_at, width, height, bytes, expires_at, purged_at')
        .eq('public_url', publicUrl)
        .maybeSingle();
      if (!live) return;
      setState({
        loading: false,
        row: (data as OriginalRow | null) ?? null,
        error: error ? error.message : null,
      });
    })();
    return () => {
      live = false;
    };
  }, [publicUrl]);

  const openOriginal = useCallback(async () => {
    const sb = getSupabase();
    if (!sb || !state.row) return;
    setOpening(true);
    const { data, error } = await sb.storage
      .from('kitchen-originals')
      .createSignedUrl(state.row.original_path, 300);
    setOpening(false);
    if (error || !data?.signedUrl) {
      setState((prev) => ({ ...prev, error: error?.message ?? 'تعذّر فتح الأصل.' }));
      return;
    }
    window.open(data.signedUrl, '_blank', 'noopener,noreferrer');
  }, [state.row]);

  if (state.loading) return <p style={muted}>…</p>;

  if (!state.row) {
    return (
      <p style={muted}>
        {state.error ?? 'مفيش أصل محفوظ للصورة دي (اترفعت قبل ما النظام يبدأ).'}
      </p>
    );
  }

  if (state.row.purged_at) {
    return (
      <p style={muted}>
        الأصل اتمسح بعد انتهاء مدة الاحتفاظ ({new Date(state.row.purged_at).toLocaleDateString('ar-EG')}) — النسخة اللي العملاء بيشوفوها لسه موجودة.
      </p>
    );
  }

  const { lat, lon, taken_at, width, height, bytes, expires_at } = state.row;
  const hasPosition = typeof lat === 'number' && typeof lon === 'number';
  const size =
    bytes == null ? null : bytes >= 1024 * 1024 ? `${(bytes / 1024 / 1024).toFixed(1)} ميجا` : `${Math.round(bytes / 1024)} كيلو`;

  return (
    <div style={{ margin: '4px 0 0' }}>
      <button type="button" onClick={() => void openOriginal()} disabled={opening} style={{ fontSize: 'var(--fs-2xs)' }}>
        {opening ? 'بيجهّز…' : 'افتح الأصل'}
      </button>
      {hasPosition ? (
        <p style={muted}>
          إحداثيات الصورة: {lat.toFixed(5)}, {lon.toFixed(5)} —{' '}
          <a href={`https://www.google.com/maps?q=${lat},${lon}`} target="_blank" rel="noreferrer">
            افتح المكان
          </a>
        </p>
      ) : (
        <p style={muted}>الصورة ملهاش إحداثيات (الكاميرا ما كتبتهاش).</p>
      )}
      <p style={muted}>
        {width && height ? `${width}×${height}` : 'مقاس غير معروف'}
        {size ? ` · ${size}` : ''}
        {taken_at ? ` · اتصوّرت ${new Date(taken_at).toLocaleString('ar-EG')}` : ''}
        {expires_at ? ` · هيتشال ${new Date(expires_at).toLocaleDateString('ar-EG')}` : ''}
      </p>
      {state.error ? <p style={{ ...muted, color: 'var(--danger, #b42318)' }}>{state.error}</p> : null}
    </div>
  );
}
