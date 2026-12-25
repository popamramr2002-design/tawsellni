'use client';

import { APP_SCOPE } from './pwa';
import { requireClient } from './settings';
import { NOT_WRITTEN, wrote } from './write';
import { getSupabase } from './supabase';

/**
 * Web Push for the panel — the browser half of the OTP alert.
 *
 * The panel registers a PushSubscription with the browser, and stores it in
 * `admin_push_subscriptions` (migration 20270105) so the `notify-otp-request`
 * Edge Function can push to this device when the panel is closed.
 *
 * Standard Web Push + VAPID, not Firebase Cloud Messaging:
 *   * FCM for the web needs its own Firebase web app, a `firebase-messaging-sw.js`
 *     competing with our own worker for the scope, a VAPID certificate anyway,
 *     and the service-account private key on the server. Chrome on Android still
 *     delivers a web push through FCM underneath, so the extra layer buys
 *     nothing here.
 *   * This path is one public key in the build, one key pair in the function
 *     secrets, and the subscription rows are plain PushSubscription JSON that
 *     any future sender can use.
 *
 * Everything here must run in a user gesture: `Notification.requestPermission()`
 * called on page load is what makes Chrome permanently block a site.
 */

/**
 * The application server's public key, committed on purpose.
 *
 * It is public by design: every browser receives it in `applicationServerKey`
 * when it subscribes, and it is useless without the private half, which lives
 * only in the `notify-otp-request` function secrets (`VAPID_PRIVATE_KEY`).
 * Committing it keeps the Pages build free of a GitHub secret it cannot read.
 *
 * Rotating the pair means: regenerate, paste the new public half here, set the
 * new private half on the function. Every device then re-subscribes on its next
 * visit (the panel notices the key mismatch by itself).
 */
export const VAPID_PUBLIC_KEY =
  'BICC2M1vBQtoWWH5iSmp9ZgYMW1nRhD3A6TcJdbn36KaJI6nYkgr0NZ6S0rtTO8ZDcbkHCpyrgyJhxRVqPMx7s4';

export const PUSH_TABLE = 'admin_push_subscriptions';

const MIGRATION_HINT =
  'جدول إشعارات الأجهزة مش متثبّت على قاعدة البيانات — طبّق 20270105_admin_push_subscriptions.sql الأول.';

const PERMISSION_HINT =
  'الحساب مش مسموح له يسجّل الجهاز — تأكد إنك داخل بحساب الإدارة وإن التحقق بخطوتين متأكد منه.';

export type PushState = 'unsupported' | 'unconfigured' | 'blocked' | 'off' | 'on';

export type PushStatus = {
  state: PushState;
  /** The push service URL this device is registered to, when it is. */
  endpoint: string | null;
  /** When the panel first stored this device. */
  subscribedAt: string | null;
};

const OFF: PushStatus = { state: 'off', endpoint: null, subscribedAt: null };

/**
 * `BEl6...` (base64url) → the bytes `pushManager.subscribe` wants.
 *
 * The array is built over its own `ArrayBuffer` on purpose: `applicationServerKey`
 * takes a `BufferSource`, and a `Uint8Array` typed over `ArrayBufferLike` is not
 * assignable to it under TypeScript 5.7+.
 */
export function urlBase64ToBytes(value: string) {
  const normalised = value.replace(/-/g, '+').replace(/_/g, '/');
  const padded = normalised + '='.repeat((4 - (normalised.length % 4)) % 4);
  const binary = atob(padded);
  const bytes = new Uint8Array(new ArrayBuffer(binary.length));
  for (let i = 0; i < binary.length; i += 1) bytes[i] = binary.charCodeAt(i);
  return bytes;
}

export function pushSupported(): boolean {
  return (
    typeof window !== 'undefined' &&
    'serviceWorker' in navigator &&
    'PushManager' in window &&
    'Notification' in window
  );
}

function sameApplicationServerKey(subscription: PushSubscription, key: Uint8Array<ArrayBuffer>): boolean {
  const current = subscription.options?.applicationServerKey;
  if (!current) return false;
  const bytes = new Uint8Array(current);
  if (bytes.length !== key.length) return false;
  for (let i = 0; i < bytes.length; i += 1) if (bytes[i] !== key[i]) return false;
  return true;
}

/** Turns a PostgREST failure into something the owner can act on. */
function explain(error: { message?: string } | null): string {
  const message = error?.message ?? '';
  if (/does not exist|schema cache|Could not find the table/i.test(message)) return MIGRATION_HINT;
  if (/row-level security|permission denied|42501/i.test(message)) return PERMISSION_HINT;
  return message || 'حصل خطأ غير متوقع.';
}

/** The registration this panel owns; the worker itself is installed by PwaRegister. */
async function currentRegistration(): Promise<ServiceWorkerRegistration | null> {
  if (!('serviceWorker' in navigator)) return null;
  try {
    return (await navigator.serviceWorker.getRegistration(APP_SCOPE)) ?? null;
  } catch {
    return null;
  }
}

/** Waits for the worker PwaRegister installs on load instead of registering a second one. */
async function readyRegistration(): Promise<ServiceWorkerRegistration> {
  const existing = await currentRegistration();
  if (existing?.active) return existing;
  return await Promise.race([
    navigator.serviceWorker.ready,
    new Promise<never>((_, reject) =>
      setTimeout(
        () => reject(new Error('عامل الخدمة لسه بيجهّز — اقفل الصفحة وافتحها تاني بعد ثانية وجرّب.')),
        8000,
      ),
    ),
  ]);
}

async function saveSubscription(subscription: PushSubscription): Promise<void> {
  const sb = requireClient();
  const { data: auth } = await sb.auth.getUser();
  const user = auth.user;
  if (!user) throw new Error('لازم تسجّل الدخول الأول.');

  const json = subscription.toJSON();
  const { data: written, error } = await sb
    .from(PUSH_TABLE)
    .upsert(
      {
        user_id: user.id,
        endpoint: json.endpoint,
        p256dh: json.keys?.p256dh ?? '',
        auth: json.keys?.auth ?? '',
        user_agent: navigator.userAgent.slice(0, 300),
        last_seen_at: new Date().toISOString(),
      },
      { onConflict: 'endpoint' },
    )
    .select('endpoint');
  if (error) throw new Error(explain(error));
  if (!wrote(written)) throw new Error(NOT_WRITTEN);
}

/** What this device's state is right now. Safe to call on mount: it never prompts. */
export async function readPushStatus(): Promise<PushStatus> {
  if (!pushSupported()) return { ...OFF, state: 'unsupported' };
  if (!VAPID_PUBLIC_KEY) return { ...OFF, state: 'unconfigured' };
  if (Notification.permission === 'denied') return { ...OFF, state: 'blocked' };

  const registration = await currentRegistration();
  const subscription = registration ? await registration.pushManager.getSubscription().catch(() => null) : null;
  if (!subscription) return OFF;

  const sb = getSupabase();
  if (!sb) return { ...OFF, state: 'unconfigured' };

  const { data, error } = await sb
    .from(PUSH_TABLE)
    .select('id, created_at')
    .eq('endpoint', subscription.endpoint)
    .maybeSingle();
  if (error) throw new Error(explain(error));

  if (!data) {
    // The browser still holds the subscription but the row is gone (a database
    // reset, or a subscription made before this table existed). Put it back
    // instead of asking for permission a second time.
    try {
      await saveSubscription(subscription);
    } catch {
      return { state: 'off', endpoint: subscription.endpoint, subscribedAt: null };
    }
    return { state: 'on', endpoint: subscription.endpoint, subscribedAt: null };
  }

  return { state: 'on', endpoint: subscription.endpoint, subscribedAt: data.created_at ?? null };
}

/**
 * Turns alerts on for this device. Must be called straight from a tap: the
 * permission prompt only counts as a user decision inside a gesture.
 */
export async function enablePush(): Promise<PushStatus> {
  if (!pushSupported()) throw new Error('المتصفح ده مش بيدعم إشعارات الويب.');
  if (!VAPID_PUBLIC_KEY) {
    throw new Error('مفتاح الإشعارات العام مش متظبّط في نسخة اللوحة — راجع VAPID_PUBLIC_KEY في admin/lib/push.ts.');
  }

  const permission =
    Notification.permission === 'granted' ? 'granted' : await Notification.requestPermission();
  if (permission === 'denied') {
    throw new Error(
      'المتصفح رفض الإشعارات للوحة. من Chrome: اضغط القفل جنب العنوان ← الإشعارات ← السماح، وبعدين ارجع هنا.',
    );
  }
  if (permission !== 'granted') throw new Error('الإذن ما اتأكدش. جرّب تاني واختار «السماح».');

  const registration = await readyRegistration();
  const key = urlBase64ToBytes(VAPID_PUBLIC_KEY);

  let subscription = await registration.pushManager.getSubscription();
  // A key pair rotated on the server leaves the old subscription unusable;
  // Chrome reports it as still present, so drop it and subscribe again.
  if (subscription && !sameApplicationServerKey(subscription, key)) {
    await subscription.unsubscribe();
    subscription = null;
  }
  if (!subscription) {
    subscription = await registration.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: key });
  }

  await saveSubscription(subscription);
  return await readPushStatus();
}

/** Turns alerts off for this device: the row goes first, so a failed unsubscribe cannot leave a live target. */
export async function disablePush(): Promise<PushStatus> {
  const registration = await currentRegistration();
  const subscription = registration ? await registration.pushManager.getSubscription().catch(() => null) : null;
  if (!subscription) return OFF;

  const sb = requireClient();
  const { data: written, error } = await sb
    .from(PUSH_TABLE)
    .delete()
    .eq('endpoint', subscription.endpoint)
    .select('endpoint');
  if (error) throw new Error(explain(error));
  if (!wrote(written)) throw new Error(NOT_WRITTEN);

  await subscription.unsubscribe().catch(() => false);
  return OFF;
}
