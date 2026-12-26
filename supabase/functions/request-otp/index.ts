// Supabase Edge Function: request-otp
// Sends a 4-digit OTP to an Egyptian number over WhatsApp (Meta Cloud API) with an SMS fallback.
// The code is stored hashed; the plain code never leaves this function.
//
// Manual mode: when `app_settings.manual_otp_enabled` is true this function calls
// no provider at all. It stores the pending request with its code and answers
// `status: 'request_received'`, and the owner reads the code in the dashboard and
// sends it over WhatsApp himself (migration 20270104). With the switch off — the
// default — nothing below the switch is reached and the Meta path is untouched.
//
// Deploy:  supabase functions deploy request-otp
// Secrets: WHATSAPP_TOKEN, WHATSAPP_PHONE_ID, WHATSAPP_TEMPLATE,
//          SMS_PROVIDER_URL, SMS_PROVIDER_TOKEN, SMS_SENDER, OTP_PEPPER
//          OTP_DEBUG=true skips delivery and returns the code to the app
//          (development projects only — never set it in production).
//          Manual mode needs no secret: the switch is a row in `app_settings`.
// deno-lint-ignore-file no-explicit-any
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

import { guard, RATE_POLICIES } from '../_shared/rate_guard.ts';

const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, 'Content-Type': 'application/json' },
  });
}

function normalisePhone(raw: string): string | null {
  const digits = raw.replace(/[^\d]/g, '');
  if (digits.startsWith('20') && digits.length === 12) return digits;
  if (digits.startsWith('0') && digits.length === 11) return `20${digits.slice(1)}`;
  if (digits.length === 10) return `20${digits}`;
  return null;
}

async function sha256(value: string): Promise<string> {
  const data = new TextEncoder().encode(value);
  const digest = await crypto.subtle.digest('SHA-256', data);
  return Array.from(new Uint8Array(digest)).map((b) => b.toString(16).padStart(2, '0')).join('');
}

/** Manual codes live ten minutes, not the automatic five. */
const MANUAL_TTL_SECONDS = 600;

/** The switch, read from `app_settings`; a missing row or a read error means off. */
async function manualModeOn(admin: any): Promise<boolean> {
  const { data, error } = await admin
    .from('app_settings')
    .select('value')
    .eq('key', 'manual_otp_enabled')
    .maybeSingle();
  if (error || !data) return false;
  const value = data.value;
  if (typeof value === 'boolean') return value;
  if (value && typeof value === 'object' && typeof value.enabled === 'boolean') return value.enabled;
  return false;
}

/**
 * The login code's length, from the panel (`app_settings` key
 * `otp_code_length`), never a constant here.
 *
 * Item 121 of the agreement list: the code is six digits, and by the owner's own
 * rule a value that varies is read from the panel. Six is the seeded value, so a
 * database that has never been edited still issues six.
 */
async function codeLength(admin: any): Promise<number> {
  const { data } = await admin
    .from('app_settings')
    .select('value')
    .eq('key', 'otp_code_length')
    .maybeSingle();
  const raw = data?.value;
  const parsed = typeof raw === 'number' ? raw : Number(String(raw ?? '').replace(/[^0-9]/g, ''));
  if (!Number.isFinite(parsed) || parsed < 4 || parsed > 8) return 6;
  return Math.trunc(parsed);
}

/** A code of the panel's length. Same randomness source as before. */
async function generateCode(admin: any): Promise<string> {
  const digits = await codeLength(admin);
  const min = 10 ** (digits - 1);
  const span = 9 * min;
  return String(Math.floor(min + Math.random() * span));
}

/**
 * Stores a pending request for the owner to send by hand. No provider is called.
 *
 * The plain code is written to `manual_code` because the owner has to read it in
 * the dashboard; `code_hash` is what `verify-otp` checks, so the verification
 * path stays exactly the one the automatic flow uses.
 */
async function storeManualRequest(admin: any, phone: string): Promise<Response> {
  const code = await generateCode(admin);
  const pepper = Deno.env.get('OTP_PEPPER') ?? '';
  const codeHash = await sha256(`${phone}:${code}:${pepper}`);
  const expiresAt = new Date(Date.now() + MANUAL_TTL_SECONDS * 1000).toISOString();

  // One live code per number: a resend replaces the pending request, so the code
  // the owner is about to send is always the one `verify-otp` will accept.
  await admin
    .from('otp_requests')
    .delete()
    .eq('phone', phone)
    .eq('delivery_mode', 'manual')
    .is('consumed_at', null);

  const { error: insertError } = await admin.from('otp_requests').insert({
    phone,
    channel: 'whatsapp',
    delivery_mode: 'manual',
    manual_code: code,
    code_hash: codeHash,
    expires_at: expiresAt,
  });
  if (insertError) {
    console.error('manual otp storage failed', insertError.message);
    return json({ error: 'storage_failed' }, 500);
  }

  return json({
    ok: true,
    status: 'request_received',
    delivery: 'manual',
    channel: 'whatsapp',
    expires_in: MANUAL_TTL_SECONDS,
    resend_after: 45,
  });
}

Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method !== 'POST') return json({ error: 'method_not_allowed' }, 405);

  // F5: one OTP request every 45 seconds per IP. The per-phone rule already
  // exists below; this one protects the function from a rotating-phone flood.
  const blocked = await guard(req, RATE_POLICIES['request-otp']);
  if (blocked) return blocked;

  let payload: { phone?: string; channel?: string };
  try {
    payload = await req.json();
  } catch {
    return json({ error: 'invalid_json' }, 400);
  }

  const phone = normalisePhone(payload.phone ?? '');
  const channel = payload.channel === 'sms' ? 'sms' : 'whatsapp';
  if (!phone) return json({ error: 'invalid_phone' }, 422);

  const admin = createClient(
    Deno.env.get('SUPABASE_URL')!,
    Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,
  );

  // throttle: one code per 45 seconds per number
  const { data: recent } = await admin
    .from('otp_requests')
    .select('created_at')
    .eq('phone', phone)
    .order('created_at', { ascending: false })
    .limit(1)
    .maybeSingle();
  if (recent && Date.now() - new Date(recent.created_at).getTime() < 45_000) {
    return json({ error: 'rate_limited', retry_after: 45 }, 429);
  }

  // Manual mode: the owner sends the code, so no provider is contacted. The
  // requested channel is ignored — the hand-off is always WhatsApp.
  if (await manualModeOn(admin)) {
    return await storeManualRequest(admin, phone);
  }

  const code = await generateCode(admin);
  const pepper = Deno.env.get('OTP_PEPPER') ?? '';
  const codeHash = await sha256(`${phone}:${code}:${pepper}`);
  const expiresAt = new Date(Date.now() + 5 * 60_000).toISOString();

  const { error: insertError } = await admin.from('otp_requests').insert({
    phone,
    channel,
    code_hash: codeHash,
    expires_at: expiresAt,
  });
  if (insertError) return json({ error: 'storage_failed' }, 500);

  const message = `كود الدخول لعمهم: ${code}\nصالح لمدة 5 دقائق. لا تشاركه مع أي شخص.`;

  // OTP_DEBUG=true means "this project has no messaging account yet": the code
  // is not sent anywhere, it only travels back in this response and the app
  // shows it as «كود التطوير». Without the flag nothing is skipped.
  const debug = Deno.env.get('OTP_DEBUG') === 'true';

  try {
    if (debug) {
      // Deliberately no provider call.
    } else if (channel === 'whatsapp') {
      const res = await fetch(
        `https://graph.facebook.com/v20.0/${Deno.env.get('WHATSAPP_PHONE_ID')}/messages`,
        {
          method: 'POST',
          headers: {
            Authorization: `Bearer ${Deno.env.get('WHATSAPP_TOKEN')}`,
            'Content-Type': 'application/json',
          },
          body: JSON.stringify({
            messaging_product: 'whatsapp',
            to: phone,
            type: 'template',
            template: {
              name: Deno.env.get('WHATSAPP_TEMPLATE') ?? 'otp_ar',
              language: { code: 'ar' },
              components: [{ type: 'body', parameters: [{ type: 'text', text: code }] }],
            },
          }),
        },
      );
      if (!res.ok) throw new Error(`whatsapp ${res.status}`);
    } else {
      const res = await fetch(Deno.env.get('SMS_PROVIDER_URL')!, {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${Deno.env.get('SMS_PROVIDER_TOKEN')}`,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify({
          sender: Deno.env.get('SMS_SENDER') ?? 'Amhom',
          to: `+${phone}`,
          message,
        }),
      });
      if (!res.ok) throw new Error(`sms ${res.status}`);
    }
  } catch (error) {
    // The code is already stored; surface a retryable error and let the user pick the other channel.
    console.error('otp delivery failed', error);
    return json({ error: 'delivery_failed' }, 502);
  }

  // Only expose the code when the explicit development flag is set.
  const debugCode = debug ? code : undefined;
  return json({
    ok: true,
    channel,
    expires_in: 300,
    resend_after: 45,
    ...(debugCode ? { debug_code: debugCode } : {}),
  });
});
