/**
 * Number and date formatting shared by every page in the panel.
 *
 * The digits are not a local choice: `app_settings.number_system` holds the one
 * value the app and the panel both print in, and he set it to Latin. So this
 * module reads that value once (`setNumberSystem`, called by the shell after it
 * loads the setting) and every formatter here follows it. The fallback is
 * Latin, never `ar-EG` — an Arabic-Indic default is what put «١,٤٣٠ ج.م» next
 * to a Latin `0` on the same screen.
 */
export type NumberSystem = 'latin' | 'arabic';

let numberSystem: NumberSystem = 'latin';

/** Called once by the shell with `app_settings.number_system`; anything else is Latin. */
export const setNumberSystem = (value: unknown): void => {
  numberSystem = value === 'arabic' ? 'arabic' : 'latin';
};

export const getNumberSystem = (): NumberSystem => numberSystem;

/** The locale every formatter here prints in: Latin digits unless he chose Arabic. */
const digitsLocale = (): string => (numberSystem === 'arabic' ? 'ar-EG' : 'ar-EG-u-nu-latn');

export const money = (value: number | string | null | undefined): string =>
  `${Number(value ?? 0).toLocaleString(digitsLocale(), { maximumFractionDigits: 2 })} ج.م`;

export const number = (value: number | string | null | undefined, digits = 0): string =>
  Number(value ?? 0).toLocaleString(digitsLocale(), {
    minimumFractionDigits: digits,
    maximumFractionDigits: digits,
  });

/**
 * Dates, printed so they cannot be misread.
 *
 * The panel used `dateStyle: 'short'` for both, and in this locale that is
 * dd/MM/yyyy with Arabic-Indic digits and RTL marks around the slashes. An RTL
 * paragraph lays those three number runs out right-to-left, so the year lands
 * at the left and the day at the right — and a single-digit day, padded with
 * the Arabic-Indic zero (a dot), reads as a tens digit: 4 December printed as
 * ٠٤/١٢/٢٠٢٦ and read as ٢٠٢٦/١٢/٤٠. The fix is not a different numeric
 * pattern; it is a month that has a name.
 */

const asDate = (value: string | null | undefined): Date | null => {
  if (!value) return null;
  const d = new Date(value);
  return Number.isNaN(d.getTime()) ? null : d;
};

/** `٤ ديسمبر ٢٠٢٦` — the date everywhere a person reads it. */
export const dateOnly = (value: string | null | undefined): string => {
  const d = asDate(value);
  return d ? d.toLocaleDateString(digitsLocale(), { day: 'numeric', month: 'long', year: 'numeric' }) : '—';
};

/** `٤ ديسمبر ٢٠٢٦، ١١:٤٠ ص` — a date that carries the time it happened. */
export const dateTime = (value: string | null | undefined): string => {
  const d = asDate(value);
  if (!d) return '—';
  // «4 ديسمبر 2026، 11:40 ص» — a comma, not the locale's «في», so a table
  // column stays one line wide.
  const day = d.toLocaleDateString(digitsLocale(), { day: 'numeric', month: 'long', year: 'numeric' });
  const time = d.toLocaleTimeString(digitsLocale(), { hour: 'numeric', minute: '2-digit' });
  return `${day}، ${time}`;
};

/** `٤ ديسمبر` — inside a row that already shows the year elsewhere. */
export const dayMonth = (value: string | null | undefined): string => {
  const d = asDate(value);
  return d ? d.toLocaleDateString(digitsLocale(), { day: 'numeric', month: 'short' }) : '—';
};

/** The machine value an `<time dateTime>` needs, so the row stays sortable and parseable. */
export const isoStamp = (value: string | null | undefined): string | undefined => {
  const d = asDate(value);
  return d ? d.toISOString() : undefined;
};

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
