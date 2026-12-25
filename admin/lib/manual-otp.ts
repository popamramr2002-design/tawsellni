'use client';

import { requireClient } from './settings';

/**
 * Manual WhatsApp OTP — the data half of `/otp`.
 *
 * The switch is one `app_settings` row (`manual_otp_enabled`, off by default).
 * The pending requests live in `otp_requests`, which is revoked from anon and
 * authenticated (0055) and carries no RLS policy, so the page reads them through
 * `admin_manual_otp_pending()` and stamps them through
 * `admin_manual_otp_mark_sent()` — both SECURITY DEFINER and both admin-only
 * (migration 20270104).
 */

export const MANUAL_OTP_SETTING = 'manual_otp_enabled';

export type PendingOtp = {
  id: string;
  phone: string;
  code: string;
  createdAt: string;
  expiresAt: string;
  sentAt: string | null;
  attempts: number;
  /**
   * Which way the code was asked to leave: `whatsapp` or `sms`. The function
   * returns it from migration 20270271; before that it is absent, and the card
   * treats an absent channel as WhatsApp, which is what it always assumed.
   */
  channel: string | null;
};

type PendingRow = {
  id?: string | null;
  phone?: string | null;
  code?: string | null;
  created_at?: string | null;
  expires_at?: string | null;
  sent_at?: string | null;
  attempts?: number | null;
  channel?: string | null;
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
    channel: row.channel ?? null,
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
