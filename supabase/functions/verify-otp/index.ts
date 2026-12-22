// Supabase Edge Function: verify-otp
// Verifies the hashed code and returns a real Supabase session for a synthetic
// phone-based account (`<digits>@phone.tawsellni.app`).
//
// The same function serves both delivery modes: a manual request (migration
// 20270104) is an ordinary `otp_requests` row with the same `sha256(phone:code:
// pepper)` hash, so nothing here distinguishes it from an automatic one. The row
// is single use (`consumed_at`, then the other live rows are dropped) and dies
// at `expires_at`, which the manual flow sets to ten minutes.
//
// Deploy:  supabase functions deploy verify-otp
// Secrets: OTP_PEPPER, OTP_PASSWORD_SECRET, SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY
// deno-lint-ignore-file no-explicit-any
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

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
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(value));
  return Array.from(new Uint8Array(digest)).map((b) => b.toString(16).padStart(2, '0')).join('');
}

// Deterministic, server-only password: the app never sees it, it only exchanges an OTP for a session.
async function accountPassword(phone: string): Promise<string> {
  return sha256(`${phone}:${Deno.env.get('OTP_PASSWORD_SECRET') ?? ''}:session`);
}

Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method !== 'POST') return json({ error: 'method_not_allowed' }, 405);

  let payload: { phone?: string; code?: string };
  try {
    payload = await req.json();
  } catch {
    return json({ error: 'invalid_json' }, 400);
  }

  const phone = normalisePhone(payload.phone ?? '');
  const code = (payload.code ?? '').trim();
  if (!phone || !/^\d{4}$/.test(code)) return json({ error: 'invalid_input' }, 422);

  const admin = createClient(
    Deno.env.get('SUPABASE_URL')!,
    Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,
  );

  const { data: otp } = await admin
    .from('otp_requests')
    .select('*')
    .eq('phone', phone)
    .is('consumed_at', null)
    .order('created_at', { ascending: false })
    .limit(1)
    .maybeSingle();

  if (!otp) return json({ error: 'no_code' }, 400);
  if (new Date(otp.expires_at).getTime() < Date.now()) return json({ error: 'expired' }, 400);
  if (otp.attempts >= 5) return json({ error: 'too_many_attempts' }, 429);

  const expected = await sha256(`${phone}:${code}:${Deno.env.get('OTP_PEPPER') ?? ''}`);
  if (expected !== otp.code_hash) {
    await admin.from('otp_requests').update({ attempts: otp.attempts + 1 }).eq('id', otp.id);
    return json({ error: 'invalid_code', attempts_left: 4 - otp.attempts }, 401);
  }

  await admin.from('otp_requests').update({ consumed_at: new Date().toISOString() }).eq('id', otp.id);
  await admin.from('otp_requests').delete().eq('phone', phone).is('consumed_at', null);

  const email = `${phone}@phone.tawsellni.app`;
  const password = await accountPassword(phone);

  const { data: created, error: createError } = await admin.auth.admin.createUser({
    email,
    password,
    email_confirm: true,
    phone,
    user_metadata: { phone },
  });

  let userId = created?.user?.id;
  if (createError && !`${createError.message}`.toLowerCase().includes('already')) {
    console.error('create user failed', createError.message);
    return json({ error: 'account_failed' }, 500);
  }

  if (!userId) {
    const { data: list } = await admin.auth.admin.listUsers();
    userId = list?.users?.find((u: any) => u.email === email || u.phone === phone)?.id;
  }
  if (!userId) return json({ error: 'account_failed' }, 500);

  // Ensure a matching public.users row exists (the app also upserts on first run).
  await admin.from('users').upsert(
    { id: userId, phone, role: 'rider' },
    { onConflict: 'id', ignoreDuplicates: true },
  );
  await admin.from('wallets').upsert(
    { user_id: userId, balance: 0, currency: 'EGP' },
    { onConflict: 'user_id', ignoreDuplicates: true },
  );

  const session = await admin.auth.signInWithPassword({ email, password });
  if (session.error || !session.data.session) {
    console.error('sign-in failed', session.error?.message);
    return json({ error: 'session_failed' }, 500);
  }

  const { data: profile } = await admin
    .from('users')
    .select('role, name, phone, last_otp_channel')
    .eq('id', userId)
    .maybeSingle();

  return json({
    ok: true,
    session: {
      access_token: session.data.session.access_token,
      refresh_token: session.data.session.refresh_token,
      expires_in: session.data.session.expires_in,
    },
    user: { id: userId, phone, ...(profile ?? {}) },
    is_new: !!createError,
  });
});
