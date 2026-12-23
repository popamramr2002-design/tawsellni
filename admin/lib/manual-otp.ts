'use client';

import { requireClient } from './settings';

/**
 * Manual WhatsApp OTP — the data half of `/otp`.
 *
 * Two switches, and they answer different questions:
 *   `manual_otp_enabled`  who sends the code — the owner by hand, or Meta;
 *   `otp_login_enabled`   whether the app offers the code at all.
 * The second one is read by the login screen (the row is public) and enforced by
 * `request-otp`, which refuses to issue a code while it is off. Turning it off
 * leaves password sign-in as the only way in, so the panel shows how many
 * accounts have never chosen a password before he flips it.
 *
 * The pending requests live in `otp_requests`, which is revoked from anon and
 * authenticated (0055) and carries no RLS policy, so the page reads them through
 * `admin_manual_otp_pending()` and stamps them through
 * `admin_manual_otp_mark_sent()` — both SECURITY DEFINER and both admin-only
 * (migration 20270104). The password coverage and the live lockouts come from
 * `admin_password_coverage()` and `admin_login_lockouts()` (migration 20270149).
 */

export const MANUAL_OTP_SETTING = 'manual_otp_enabled';

/** Whether the app offers the code path. Read by the login screen as well. */
export const OTP_LOGIN_SETTING = 'otp_login_enabled';

export type PendingOtp = {
  id: string;
  phone: string;
  code: string;
  createdAt: string;
  expiresAt: string;
  sentAt: string | null;
  attempts: number;
};

type PendingRow = {
  id?: string | null;
  phone?: string | null;
  code?: string | null;
  created_at?: string | null;
  expires_at?: string | null;
  sent_at?: string | null;
  attempts?: number | null;
};

/** One row as the RPC returns it, with every field the card renders. */
export function toPending(row: PendingRow): PendingOtp | null {
  const id = String(row.id ?? '');
  if (!id) return null;
  return {
    id,
    phone: String(row.phone ?? ''),
    code: String(row.code ?? ''),
    createdAt: row.created_at ?? new Date().toISOString(),
    expiresAt: row.expires_at ?? new Date().toISOString(),
    sentAt: row.sent_at ?? null,
    attempts: Number(row.attempts ?? 0),
  };
}

export async function loadPendingOtp(): Promise<PendingOtp[]> {
  const sb = requireClient();
  const { data, error } = await sb.rpc('admin_manual_otp_pending');
  if (error) {
    throw new Error(
      /function|does not exist|schema cache/i.test(error.message)
        ? 'صفحة الأكواد اليدوية مش مثبّتة على قاعدة البيانات — طبّق 20270104_manual_otp_mode.sql أولًا.'
        : `تعذّر تحميل الطلبات: ${error.message}`,
    );
  }
  const rows = Array.isArray(data) ? (data as PendingRow[]) : [];
  return rows.map(toPending).filter((row): row is PendingOtp => row !== null);
}

export async function markSent(id: string): Promise<boolean> {
  const sb = requireClient();
  const { data, error } = await sb.rpc('admin_manual_otp_mark_sent', { p_id: id });
  if (error) throw new Error(`تعذّر تحديث الطلب: ${error.message}`);
  return data === true;
}

/**
 * `201012345678` for anything the OTP function stores.
 *
 * `request-otp` saves the international form already; the other shapes are here
 * so a hand-typed number or an old local row still opens the right chat.
 */
export function internationalPhone(raw: string): string {
  const digits = raw.replace(/[^\d]/g, '');
  if (!digits) return '';
  if (digits.startsWith('20')) return digits;
  if (digits.startsWith('0')) return `20${digits.slice(1)}`;
  if (digits.length === 10) return `20${digits}`;
  return digits;
}

/** The message he sends, in the same words as the automatic template. */
export function whatsappMessage(code: string): string {
  return `كود الدخول لعمهم: ${code}\nصالح لمدة 10 دقائق. لا تشاركه مع أي شخص.`;
}

/**
 * A `wa.me` link opens the WhatsApp app on the driver's number with the message
 * already typed, so the owner only taps send. No Business account, no API: the
 * message leaves from his own phone.
 */
export function whatsappLink(phone: string, code: string): string {
  return `https://wa.me/${internationalPhone(phone)}?text=${encodeURIComponent(whatsappMessage(code))}`;
}

/** How long the driver has been waiting, short enough for a phone row. */
export function waitedLabel(createdAt: string, now: number = Date.now()): string {
  const started = new Date(createdAt).getTime();
  if (!Number.isFinite(started)) return '—';
  const seconds = Math.max(0, Math.round((now - started) / 1000));
  if (seconds < 60) return `${seconds} ثانية`;
  const minutes = Math.floor(seconds / 60);
  if (minutes < 60) return `${minutes} دقيقة`;
  const hours = Math.floor(minutes / 60);
  return `${hours} ساعة`;
}

/** `10:42` for the «مُرسل» badge, in the phone's own time zone. */
export function clockLabel(value: string): string {
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return '—';
  return date.toLocaleTimeString('ar-EG', { hour: '2-digit', minute: '2-digit' });
}

/**
 * The switch as the `app_settings` row holds it: a bare boolean, `{enabled:true}`,
 * or nothing at all (which means off). The Edge Function reads it the same way.
 */
export function readManualOtpEnabled(raw: unknown): boolean {
  if (typeof raw === 'boolean') return raw;
  if (raw && typeof raw === 'object' && 'enabled' in raw) {
    return (raw as { enabled?: unknown }).enabled === true;
  }
  return false;
}

/**
 * The code-path switch. Unlike the manual one this defaults to *on* when the row
 * is missing: the code is how everybody signs in today, and a missing row must
 * not read as "the owner turned sign-in off". `request-otp` uses the same rule.
 */
export function readOtpLoginEnabled(raw: unknown): boolean {
  if (typeof raw === 'boolean') return raw;
  if (raw && typeof raw === 'object' && 'enabled' in raw) {
    return (raw as { enabled?: unknown }).enabled !== false;
  }
  return true;
}

export type PasswordCoverage = {
  total: number;
  withoutPassword: number;
};

/** Accounts in total, and how many have never chosen a password. */
export async function loadPasswordCoverage(): Promise<PasswordCoverage> {
  const sb = requireClient();
  const { data, error } = await sb.rpc('admin_password_coverage');
  if (error) {
    throw new Error(
      /function|does not exist|schema cache/i.test(error.message)
        ? 'تقرير كلمات المرور مش مثبّت على قاعدة البيانات — طبّق 20270149_password_login.sql أولًا.'
        : `تعذّر تحميل عدد الحسابات: ${error.message}`,
    );
  }
  const row = (Array.isArray(data) ? data[0] : data) as
    | { total?: number | string | null; without_password?: number | string | null }
    | null;
  return {
    total: Number(row?.total ?? 0),
    withoutPassword: Number(row?.without_password ?? 0),
  };
}

/**
 * What the switch hint says, in the owner's words.
 *
 * The warning is the point: hiding the code path while accounts have no password
 * locks those people out, and the sentence has to say so with the number, not
 * with a shrug.
 */
export function coverageHint(coverage: PasswordCoverage | null, enabled: boolean): string {
  if (!coverage) {
    return enabled
      ? 'مفتوح: شاشة الدخول بتعرض «الدخول بكود»، والكود بيتولّد ستة أرقام.'
      : 'مقفول: الكود مش معروض ومش مقبول. الدخول بكلمة المرور بس.';
  }
  if (enabled) {
    return `مفتوح: الكود معروض على شاشة الدخول كطريقة تانية للدخول. ${coverage.withoutPassword} من ${coverage.total} حساب لسه مالكش كلمة مرور.`;
  }
  if (coverage.withoutPassword > 0) {
    return `مقفول: ${coverage.withoutPassword} حساب مالهمش كلمة مرور ومش هيقدروا يدخلوا غير لما يحددوها. افتح المفتاح لحد ما يحددوها.`;
  }
  return 'مقفول: كل الحسابات عندها كلمة مرور، والكود مش معروض ولا مقبول.';
}

export type LoginLockout = {
  kind: string;
  subject: string;
  failures: number;
  minutesLeft: number;
};

/** Lockouts in force right now, for the support question «مش عارف أدخل». */
export async function loadLockouts(): Promise<LoginLockout[]> {
  const sb = requireClient();
  const { data, error } = await sb.rpc('admin_login_lockouts');
  if (error) {
    throw new Error(`تعذّر تحميل حالات القفل: ${error.message}`);
  }
  const rows = Array.isArray(data) ? (data as Record<string, unknown>[]) : [];
  return rows.map((row) => ({
    kind: String(row.kind ?? ''),
    subject: String(row.subject ?? ''),
    failures: Number(row.failures ?? 0),
    minutesLeft: Number(row.minutes_left ?? 0),
  }));
}

/** `01012345678` for a stored `phone:201012345678`, and the IP as it came. */
export function subjectLabel(subject: string): string {
  const [kind, ...rest] = subject.split(':');
  const value = rest.join(':');
  if (kind !== 'phone') return value || subject;
  const digits = value.replace(/[^\d]/g, '');
  if (digits.startsWith('20') && digits.length === 12) return `0${digits.slice(2)}`;
  return value;
}

/** «رقم · 12 دقيقة» — one line the owner can read at a glance. */
export function lockoutLabel(lock: LoginLockout): string {
  const what = lock.kind === 'otp' ? 'كود' : 'كلمة مرور';
  const minutes = Math.max(1, Math.round(lock.minutesLeft));
  return `${subjectLabel(lock.subject)} · ${what} · باقي ${minutes} دقيقة`;
}
