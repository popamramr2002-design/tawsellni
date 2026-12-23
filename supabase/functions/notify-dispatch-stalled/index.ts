// Supabase Edge Function: notify-dispatch-stalled
//
// The escalation half of kitchen dispatch. `escalate_stale_kitchen_dispatches()`
// (migration 20270108) runs every minute on pg_cron and inserts a row into
// `kitchen_dispatch_alerts` when a kitchen order has sat in the auction longer
// than the operator's timeout. A database webhook on that INSERT calls this
// function, which pushes to every admin device — the same shape as
// `notify-otp-request`, on purpose: one push path to maintain, not two.
//
// Why a webhook and not a call from cron: the function's URL contains the
// project ref, which SQL does not know. A webhook is configured once in the
// dashboard and carries the URL with it.
//
// Deploy:  supabase functions deploy notify-dispatch-stalled
// Secrets: VAPID_PUBLIC_KEY, VAPID_PRIVATE_KEY, VAPID_SUBJECT, PUSH_WEBHOOK_SECRET
//          (SUPABASE_URL / SUPABASE_SERVICE_ROLE_KEY are injected by the platform.)
//          Missing names fall back to the locked `admin_push_secrets` table.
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

/** The function secret first, the locked table second. */
async function readSetting(admin: any, name: string): Promise<string> {
  const fromEnv = Deno.env.get(name);
  if (fromEnv) return fromEnv;

  const { data, error } = await admin
    .from('admin_push_secrets')
    .select('value')
    .eq('key', name)
    .maybeSingle();

  if (error) {
    console.error(`notify-dispatch-stalled: ${name} is neither a function secret nor readable from admin_push_secrets (${error.message})`);
    return '';
  }
  return typeof data?.value === 'string' ? data.value : '';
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
 * The minutes are in the title because that is the line Android renders largest,
 * and the number is the whole message: food is cooked and nobody is carrying it.
 */
function notificationFor(record: Record<string, unknown>): Record<string, unknown> {
  const minutes = Number(record.minutes_waiting ?? 0);
  return {
    title: minutes > 0 ? `طلب أكل مستني كابتن — ${minutes} دقيقة` : 'طلب أكل مستني كابتن',
    body: 'مفيش كابتن قبل الطلب. افتح «طلبات المطابخ» وحلّها أو ابعت لحد.',
    // Relative to the service worker's scope, so the same payload works at
    // /tawsellni/admin/ on GitHub Pages and at / anywhere else.
    url: 'kitchens/orders/',
    tag: `kitchen-dispatch-${record.order_id ?? 'unknown'}`,
    order_id: record.order_id ?? null,
    kitchen_id: record.kitchen_id ?? null,
    minutes_waiting: minutes,
    created_at: record.created_at ?? null,
  };
}

Deno.serve(async (req: Request) => {
  if (req.method !== 'POST') return json({ error: 'method_not_allowed' }, 405);

  const admin = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);

  // Fail closed: with no secret configured anywhere, every call is refused.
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
  if (event?.table && event.table !== 'kitchen_dispatch_alerts') {
    return json({ skipped: 'not_kitchen_dispatch_alerts' });
  }

  const vapid = await readVapid(admin);
  if (!vapid) {
    console.error('notify-dispatch-stalled: VAPID_PUBLIC_KEY / VAPID_PRIVATE_KEY / VAPID_SUBJECT missing');
    return json({ error: 'vapid_not_configured' }, 500);
  }

  const { data, error } = await admin
    .from('admin_push_subscriptions')
    .select('id, endpoint, p256dh, auth, failure_count')
    .order('created_at', { ascending: true });

  if (error) {
    console.error('notify-dispatch-stalled: subscription read failed', error.message);
    return json({ error: 'subscription_read_failed' }, 500);
  }

  const subscriptions = (data ?? []) as SubscriptionRow[];
  if (subscriptions.length === 0) {
    // Not an error: he has not opened the panel on a device yet. The orders
    // page still shows the stalled row when he opens it.
    console.warn('notify-dispatch-stalled: no admin device is subscribed');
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
        // Ten minutes: an escalation that lands after the operator has already
        // looked at the panel is noise, and the row stays on the page anyway.
        { ttlSeconds: 600 },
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
        // 404/410: the browser threw this subscription away.
        removed += 1;
        await admin.from('admin_push_subscriptions').delete().eq('id', subscription.id);
        return;
      }

      failed += 1;
      await admin
        .from('admin_push_subscriptions')
        .update({ last_error: result.error ?? 'send_failed', failure_count: (subscription.failure_count ?? 0) + 1 })
        .eq('id', subscription.id);
    }),
  );

  return json({ ok: true, sent, removed, failed, devices: subscriptions.length });
});
