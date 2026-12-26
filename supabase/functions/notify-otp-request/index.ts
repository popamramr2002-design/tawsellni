// Supabase Edge Function: notify-otp-request
//
// The push half of manual OTP mode. A database webhook on `otp_requests` INSERT
// calls this function; it looks up every admin device that subscribed from the
// panel and sends one Web Push notification per device, so the owner's phone
// alerts him with the panel closed.
//
// It only ever acts on manual rows (`delivery_mode = 'manual'`). Automatic rows
// are answered with `skipped` and no work: the Meta path stays exactly as it was.
//
// Deploy:  supabase functions deploy notify-otp-request
// Secrets: VAPID_PUBLIC_KEY, VAPID_PRIVATE_KEY, VAPID_SUBJECT, PUSH_WEBHOOK_SECRET
//          (SUPABASE_URL / SUPABASE_SERVICE_ROLE_KEY are injected by the platform.)
//          If a name is not set as a function secret, the value is read from the
//          locked `admin_push_secrets` table instead — same name, same meaning.
//          Function secrets win when both exist, so setting them later needs no
//          code change. See docs/PUSH_NOTIFICATIONS.md.
// JWT:     verify_jwt = false in supabase/config.toml — the caller is a database
//          webhook, which authenticates with PUSH_WEBHOOK_SECRET instead.
//
// deno-lint-ignore-file no-explicit-any
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

import { sendPush, type VapidConfig } from '../_shared/webpush.ts';

type SubscriptionRow = {
  id: string;
  endpoint: string;
  p256dh: string;
  auth: string;
  failure_count: number | null;
};

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
}

/** Constant-time compare, so the secret cannot be guessed a character at a time. */
function secretMatches(provided: string | null, expected: string): boolean {
  if (!expected || !provided || provided.length !== expected.length) return false;
  let diff = 0;
  for (let i = 0; i < expected.length; i += 1) diff |= provided.charCodeAt(i) ^ expected.charCodeAt(i);
  return diff === 0;
}

/**
 * One setting: the function secret first, the locked table second.
 *
 * `admin_push_secrets` has RLS on and no policy, so only the service role can
 * read it — which is exactly the client this function builds. The table exists
 * because setting function secrets needs the `edge_functions_secrets_write`
 * permission, which the deploy token for this project does not carry.
 */
async function readSetting(admin: any, name: string): Promise<string> {
  const fromEnv = Deno.env.get(name);
  if (fromEnv) return fromEnv;

  const { data, error } = await admin
    .from('admin_push_secrets')
    .select('value')
    .eq('key', name)
    .maybeSingle();

  if (error) {
    console.error(`notify-otp-request: ${name} is neither a function secret nor readable from admin_push_secrets (${error.message})`);
    return '';
  }
  return typeof data?.value === 'string' ? data.value : '';
}

/** `201012345678` → `01012345678`, so the notification shows the number he knows. */
function localPhone(raw: unknown): string {
  const digits = String(raw ?? '').replace(/\D/g, '');
  if (digits.startsWith('20') && digits.length === 12) return `0${digits.slice(2)}`;
  return digits;
}

async function readVapid(admin: any): Promise<VapidConfig | null> {
  const [publicKey, privateKey, subject] = await Promise.all([
    readSetting(admin, 'VAPID_PUBLIC_KEY'),
    readSetting(admin, 'VAPID_PRIVATE_KEY'),
    readSetting(admin, 'VAPID_SUBJECT'),
  ]);
  if (!publicKey || !privateKey || !subject) return null;
  return { publicKey, privateKey, subject };
}

/**
 * What the phone shows.
 *
 * The driver's number is in the title because that is the line Android shows
 * largest on the lock screen. The code itself is deliberately not here: it is a
 * login code, and a lock screen is not a private place. One tap opens the page
 * where the code is, which is where the owner acts anyway.
 */
function notificationFor(record: Record<string, unknown>): Record<string, unknown> {
  // A test call says so, and asks for nothing: the whole point of a test is that
  // the owner reads it on a locked screen and knows no driver is waiting. It is
  // opt-in on the payload (`test: true`), so no real row can ever produce it.
  if (record.test === true) {
    return {
      title: 'إشعار تجريبي — كود الدخول بيوصلك هنا',
      body: 'دي تجربة من لوحة الإدارة: مفيش سواق مستني ومفيش كود مطلوب. اضغط لفتح «أكواد الدخول».',
      url: 'otp/',
      tag: 'otp-test',
      request_id: null,
      phone: null,
      created_at: new Date().toISOString(),
    };
  }

  const phone = localPhone(record.phone);
  return {
    title: phone ? `كود دخول مطلوب — ${phone}` : 'كود دخول مطلوب',
    body: 'سواق مستني كود. اضغط لفتح «أكواد الدخول» وابعته من واتساب. صالح 10 دقايق.',
    // Relative to the service worker's scope, so the same payload works at
    // /tawsellni/admin/ on GitHub Pages and at / anywhere else.
    url: 'otp/',
    tag: 'otp-request',
    request_id: record.id ?? null,
    phone,
    created_at: record.created_at ?? null,
  };
}

Deno.serve(async (req: Request) => {
  if (req.method !== 'POST') return json({ error: 'method_not_allowed' }, 405);

  const admin = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);

  // Fail closed: with no secret configured anywhere, every call is refused, so a
  // half-finished deploy cannot be used to push to the owner's phone.
  const expected = await readSetting(admin, 'PUSH_WEBHOOK_SECRET');
  if (!secretMatches(req.headers.get('x-webhook-secret'), expected)) {
    return json({ error: 'unauthorized' }, 401);
  }

  let event: any;
  try {
    event = await req.json();
  } catch {
    return json({ error: 'invalid_json' }, 400);
  }

  const record = event?.record;
  if (!record || typeof record !== 'object') return json({ error: 'missing_record' }, 400);
  if (event?.table && event.table !== 'otp_requests') return json({ skipped: 'not_otp_requests' });

  // The webhook fires on every INSERT. Only a manual row is waiting for the
  // owner; an automatic row was already delivered by Meta or SMS.
  if (record.delivery_mode !== 'manual') return json({ skipped: 'auto' });
  if (record.consumed_at) return json({ skipped: 'consumed' });
  if (record.expires_at && new Date(record.expires_at).getTime() <= Date.now()) {
    return json({ skipped: 'expired' });
  }

  const vapid = await readVapid(admin);
  if (!vapid) {
    console.error('notify-otp-request: VAPID_PUBLIC_KEY / VAPID_PRIVATE_KEY / VAPID_SUBJECT missing');
    return json({ error: 'vapid_not_configured' }, 500);
  }

  const { data, error } = await admin
    .from('admin_push_subscriptions')
    .select('id, endpoint, p256dh, auth, failure_count')
    .order('created_at', { ascending: true });

  if (error) {
    console.error('notify-otp-request: subscription read failed', error.message);
    return json({ error: 'subscription_read_failed' }, 500);
  }

  const subscriptions = (data ?? []) as SubscriptionRow[];
  if (subscriptions.length === 0) {
    // Not an error: he has not opened the panel on a device yet. The 20-second
    // refresh on /otp is still the fallback.
    console.warn('notify-otp-request: no admin device is subscribed');
    return json({ ok: true, sent: 0, devices: 0 });
  }

  const payload = notificationFor(record);
  const now = new Date().toISOString();
  let sent = 0;
  let removed = 0;
  let failed = 0;

  await Promise.all(
    subscriptions.map(async (subscription) => {
      const result = await sendPush(
        { endpoint: subscription.endpoint, p256dh: subscription.p256dh, auth: subscription.auth },
        payload,
        vapid,
        // 15 minutes: the code dies after 10, so a push that lands later is noise.
        { ttlSeconds: 900 },
      );

      if (result.ok) {
        sent += 1;
        await admin
          .from('admin_push_subscriptions')
          .update({ last_success_at: now, last_error: null, failure_count: 0 })
          .eq('id', subscription.id);
        return;
      }

      if (result.gone) {
        // 404/410: the browser threw this subscription away. Delete the row so
        // the next request does not spend a send on it.
        removed += 1;
        await admin.from('admin_push_subscriptions').delete().eq('id', subscription.id);
        return;
      }

      failed += 1;
      console.error('notify-otp-request: send failed', subscription.id, result.status, result.error);
      await admin
        .from('admin_push_subscriptions')
        .update({
          last_error: `${result.status || 'network'} ${result.error ?? ''}`.trim().slice(0, 300),
          failure_count: (subscription.failure_count ?? 0) + 1,
        })
        .eq('id', subscription.id);
    }),
  );

  // Always 200 once the work is done: a retry would push the same alert again.
  return json({ ok: true, sent, removed, failed, devices: subscriptions.length });
});
