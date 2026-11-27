/** Arabic/Egyptian formatting shared by the Step 11 pages. */

export const money = (value: number | string | null | undefined): string =>
  `${Number(value ?? 0).toLocaleString('ar-EG', { maximumFractionDigits: 2 })} ج.م`;

export const number = (value: number | string | null | undefined, digits = 0): string =>
  Number(value ?? 0).toLocaleString('ar-EG', {
    minimumFractionDigits: digits,
    maximumFractionDigits: digits,
  });

export const dateTime = (value: string | null | undefined): string =>
  value
    ? new Date(value).toLocaleString('ar-EG', { dateStyle: 'short', timeStyle: 'short' })
    : '—';

export const dateOnly = (value: string | null | undefined): string =>
  value ? new Date(value).toLocaleDateString('ar-EG', { dateStyle: 'medium' }) : '—';

/** `YYYY-MM-DDTHH:mm` in local time, the value an <input type="datetime-local"> wants. */
export const toLocalInput = (value: string | null | undefined): string => {
  if (!value) return '';
  const d = new Date(value);
  if (Number.isNaN(d.getTime())) return '';
  const pad = (n: number) => String(n).padStart(2, '0');
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}T${pad(d.getHours())}:${pad(d.getMinutes())}`;
};

export const fromLocalInput = (value: string): string | null =>
  value ? new Date(value).toISOString() : null;

export const isoDay = (d: Date): string => {
  const pad = (n: number) => String(n).padStart(2, '0');
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
};

/** Human error for a Supabase failure (the `message` is the only trustworthy field). */
export const errorText = (err: unknown): string =>
  err instanceof Error ? err.message : typeof err === 'string' ? err : 'خطأ غير معروف';

const csvCell = (value: unknown): string => {
  const text = value == null ? '' : String(value);
  return /[",\n\r]/.test(text) ? `"${text.replace(/"/g, '""')}"` : text;
};

/** Builds a CSV string with a UTF-8 BOM so Excel opens Arabic correctly. */
export const toCsv = (rows: Record<string, unknown>[], headers?: string[]): string => {
  if (rows.length === 0) return '\uFEFF';
  const cols = headers ?? Object.keys(rows[0]);
  const head = cols.map(csvCell).join(',');
  const body = rows.map((row) => cols.map((col) => csvCell(row[col])).join(',')).join('\r\n');
  return `\uFEFF${head}\r\n${body}`;
};

export const downloadCsv = (filename: string, rows: Record<string, unknown>[], headers?: string[]): void => {
  const blob = new Blob([toCsv(rows, headers)], { type: 'text/csv;charset=utf-8;' });
  const url = URL.createObjectURL(blob);
  const link = document.createElement('a');
  link.href = url;
  link.download = filename.endsWith('.csv') ? filename : `${filename}.csv`;
  document.body.appendChild(link);
  link.click();
  link.remove();
  URL.revokeObjectURL(url);
};
