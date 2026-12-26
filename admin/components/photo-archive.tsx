'use client';

import { Zip, ZipPassThrough } from 'fflate';
import { useCallback, useEffect, useRef, useState } from 'react';

import { getSupabase } from '@/lib/supabase';

type MonthRow = {
  month: string;
  files: number;
  bytes: number;
  downloaded_at: string | null;
  downloaded_by: string | null;
};

type ArchiveFile = { id: string; original_path: string; bytes: number | null };

const CHUNK = 1024 * 1024;

const size = (bytes: number): string =>
  bytes >= 1024 * 1024 * 1024
    ? `${(bytes / 1024 / 1024 / 1024).toFixed(2)} جيجا`
    : `${Math.round(bytes / 1024 / 1024)} ميجا`;

const monthLabel = (month: string): string =>
  new Date(`${month}T00:00:00`).toLocaleDateString('ar-EG', { month: 'long', year: 'numeric' });

type SaveHandle = {
  createWritable: () => Promise<{
    write: (chunk: Uint8Array) => Promise<void>;
    close: () => Promise<void>;
  }>;
};

/**
 * The monthly archive of kitchen photo originals.
 *
 * The purge deletes a month's originals only after that month's archive has been
 * downloaded once, so this is the step that unlocks the deletion — not a
 * convenience beside it. Downloading writes the zip straight to the operator's
 * disk as it is built: nothing is staged on the server, so there is no file to
 * clean up afterwards and no size limit to hit. A month of 1500 photos is 6–7
 * GB, which is why the archive is streamed rather than assembled in memory.
 */
export function PhotoArchive() {
  const [months, setMonths] = useState<MonthRow[]>([]);
  const [loading, setLoading] = useState(true);
  const [busyMonth, setBusyMonth] = useState<string | null>(null);
  const [progress, setProgress] = useState<{ done: number; total: number; bytes: number } | null>(null);
  const [message, setMessage] = useState<{ tone: 'ok' | 'error'; text: string } | null>(null);
  const cancelled = useRef(false);

  const load = useCallback(async () => {
    const sb = getSupabase();
    if (!sb) return;
    setLoading(true);
    const { data, error } = await sb.rpc('photo_original_archive_months');
    setLoading(false);
    if (error) {
      setMessage({ tone: 'error', text: `تعذّر تحميل الأشهر: ${error.message}` });
      return;
    }
    setMonths((data ?? []) as MonthRow[]);
  }, []);

  useEffect(() => {
    void load();
  }, [load]);

  const download = useCallback(
    async (month: string) => {
      const sb = getSupabase();
      if (!sb) return;

      // The picker must be opened from the click itself, before any await.
      const picker = (window as unknown as { showSaveFilePicker?: (o: unknown) => Promise<SaveHandle> })
        .showSaveFilePicker;
      if (!picker) {
        setMessage({
          tone: 'error',
          text: 'نزّل الأرشيف من Chrome أو Edge: الأرشيف بيتكتب على القرص وإنت بتنزّله، ومتصفح تاني هيحاول يحمّله في الذاكرة وده مش هينفع لحجمه.',
        });
        return;
      }

      setMessage(null);
      setBusyMonth(month);
      setProgress({ done: 0, total: 0, bytes: 0 });
      cancelled.current = false;

      try {
        const handle = await picker({
          suggestedName: `أصول-صور-المطابخ-${month}.zip`,
          types: [{ description: 'ZIP', accept: { 'application/zip': ['.zip'] } }],
        });
        const writable = await handle.createWritable();

        const { data: rows, error: listError } = await sb.rpc('photo_original_archive_files', {
          p_month: month,
        });
        if (listError) throw new Error(listError.message);
        const files = (rows ?? []) as ArchiveFile[];
        if (files.length === 0) throw new Error('مفيش أصول في الشهر ده.');
        setProgress({ done: 0, total: files.length, bytes: 0 });

        // fflate hands back chunks synchronously; they are queued here and
        // written to the file one after another, so memory stays at one photo.
        let pending: Uint8Array[] = [];
        let writeError: unknown = null;
        const zip = new Zip((err, chunk) => {
          if (err) writeError = err;
          if (chunk) pending.push(chunk);
        });
        const drain = async () => {
          while (pending.length > 0) {
            const chunk = pending.shift() as Uint8Array;
            await writable.write(chunk);
          }
        };

        let written = 0;
        for (let i = 0; i < files.length; i += 1) {
          if (writeError) throw writeError;
          const file = files[i];
          const { data: blob, error: downloadError } = await sb.storage
            .from('kitchen-originals')
            .download(file.original_path);
          if (downloadError || !blob) {
            throw new Error(`تعذّر تنزيل ${file.original_path}: ${downloadError?.message ?? 'ملف فاضي'}`);
          }
          const body = new Uint8Array(await blob.arrayBuffer());
          const entry = new ZipPassThrough(file.original_path);
          zip.add(entry);
          for (let at = 0; at < body.length; at += CHUNK) {
            const end = Math.min(at + CHUNK, body.length);
            entry.push(body.subarray(at, end), end >= body.length);
            await drain();
          }
          written += body.length;
          setProgress({ done: i + 1, total: files.length, bytes: written });
        }

        zip.end();
        await drain();
        await writable.close();

        // Recorded only after the file is closed on disk. A download that dies
        // half way leaves the month unarchived, and the purge keeps waiting.
        const { error: markError } = await sb.rpc('mark_photo_archive_downloaded', {
          p_month: month,
          p_files: files.length,
          p_bytes: written,
        });
        if (markError) throw new Error(markError.message);

        setMessage({
          tone: 'ok',
          text: `اتنزّل أرشيف ${monthLabel(month)} — ${files.length} صورة، ${size(written)}. الشهر ده بقى مسموح يتمسح بعد مدة الاحتفاظ.`,
        });
        await load();
      } catch (error) {
        setMessage({
          tone: 'error',
          text: error instanceof Error ? error.message : 'تعذّر تنزيل الأرشيف.',
        });
      } finally {
        setBusyMonth(null);
        setProgress(null);
      }
    },
    [load],
  );

  return (
    <div>
      <p style={{ color: 'var(--muted)', fontSize: 'var(--fs-xs)', marginTop: 0 }}>
        التنظيف ما بيمسحش أصل قبل ما أرشيف شهره يتنزّل مرة واحدة على الأقل. اختار الشهر، هيتنزّل ملف
        مضغوط فيه كل أصوله، وبيتسجل مين نزّله وامتى.
      </p>

      {loading ? (
        <p>جارٍ تحميل الأشهر…</p>
      ) : months.length === 0 ? (
        <p style={{ color: 'var(--muted)', fontSize: 'var(--fs-xs)' }}>مفيش أصول محفوظة لسه.</p>
      ) : (
        <table style={{ width: '100%', fontSize: 'var(--fs-xs)', borderCollapse: 'collapse' }}>
          <thead>
            <tr style={{ textAlign: 'right', color: 'var(--muted)' }}>
              <th style={{ padding: '6px 4px' }}>الشهر</th>
              <th style={{ padding: '6px 4px' }}>الصور</th>
              <th style={{ padding: '6px 4px' }}>الحجم</th>
              <th style={{ padding: '6px 4px' }}>الأرشيف</th>
              <th style={{ padding: '6px 4px' }} />
            </tr>
          </thead>
          <tbody>
            {months.map((row) => (
              <tr key={row.month} style={{ borderTop: '1px solid var(--border)' }}>
                <td style={{ padding: '6px 4px' }}>{monthLabel(row.month)}</td>
                <td style={{ padding: '6px 4px' }}>{row.files}</td>
                <td style={{ padding: '6px 4px' }}>{size(Number(row.bytes ?? 0))}</td>
                <td style={{ padding: '6px 4px', color: row.downloaded_at ? 'inherit' : 'var(--muted)' }}>
                  {row.downloaded_at
                    ? `اتنزّل ${new Date(row.downloaded_at).toLocaleDateString('ar-EG')}`
                    : 'لسه ما اتنزّلش — الحذف موقوف'}
                </td>
                <td style={{ padding: '6px 4px' }}>
                  <button
                    type="button"
                    className="btn"
                    disabled={busyMonth !== null}
                    onClick={() => void download(row.month)}
                  >
                    {busyMonth === row.month ? 'بيتنزّل…' : 'نزّل أصول الشهر'}
                  </button>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      )}

      {progress ? (
        <p style={{ fontSize: 'var(--fs-2xs)', color: 'var(--muted)' }}>
          {progress.done} / {progress.total} صورة · {size(progress.bytes)} — سيب الصفحة مفتوحة لحد ما يخلص.
        </p>
      ) : null}

      {message ? (
        <p
          style={{
            fontSize: 'var(--fs-xs)',
            color: message.tone === 'error' ? 'var(--danger, #b42318)' : 'inherit',
          }}
        >
          {message.text}
        </p>
      ) : null}
    </div>
  );
}
