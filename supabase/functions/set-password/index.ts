// Supabase Edge Function: set-password
//
// Chooses the password a phone account signs in with.
//
// Called with the session the code just produced, so the person has already
// proved they hold the number. The password is handed to Supabase Auth
// (`admin.updateUserById`) and never written down by this project: Supabase stores
// it hashed. `users.password_set_at` records only *that* one was chosen, which is
// what the login screen asks before offering this.
//
// Eight digits, matching `AppConfig.passwordLength` in the app. Six is the OTP's
// length and the two are deliberately different: the code is typed quickly off a
// message, the password is remembered. The shape is checked here, and so are the
// two obvious choices — one repeated digit and a straight run — because a
// password of `00000000` is the first entry of every guessing list.
//
// Deploy:  supabase functions deploy set-password
// Secrets: SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY
// Header:  Authorization: Bearer <access token from verify-otp>
// Body:    { "password": "48271930" }
// deno-lint-ignore-file no-explicit-any
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

import { weakPasswordReason } from '../_shared/otp_code.ts';
import { isPasswordShape, PASSWORD_LENGTH } from '../_shared/phone.ts';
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

export interface SetPasswordDeps {
  rateLimit: (req: Request) => Promise<Response | null>;
  /** The account id behind the bearer token, or null when the token is not one. */
  resolveUser: (token: string) => Promise<string | null>;
  updatePassword: (userId: string, password: string) => Promise<{ error: string | null }>;
  /** Records that a password now exists, after it actually changed. */
  stamp: (userId: string) => Promise<void>;
}

/** The whole endpoint, with Supabase behind [SetPasswordDeps] so it can be driven in tests. */
export async function handleSetPassword(req: Request, deps: SetPasswordDeps): Promise<Response> {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method !== 'POST') return json({ error: 'method_not_allowed' }, 405);

  const blocked = await deps.rateLimit(req);
  if (blocked) return blocked;

  const token = (req.headers.get('Authorization') ?? '').replace(/^Bearer\s+/i, '').trim();
  if (!token) return json({ error: 'not_authenticated' }, 401);

  let payload: { password?: string };
  try {
    payload = await req.json();
  } catch {
    return json({ error: 'invalid_json' }, 400);
  }

  const password = payload.password ?? '';
  if (!isPasswordShape(password)) {
    return json({ error: 'password_shape', length: PASSWORD_LENGTH }, 422);
  }
  const weak = weakPasswordReason(password);
  if (weak === 'repeated') return json({ error: 'password_repeated' }, 422);
  if (weak === 'sequence') return json({ error: 'password_sequence' }, 422);

  // The session is the proof of ownership; a caller cannot name somebody else's
  // account here because the id comes from the token, never from the body.
  const userId = await deps.resolveUser(token);
  if (!userId) return json({ error: 'not_authenticated' }, 401);

  const { error } = await deps.updatePassword(userId, password);
  if (error) {
    // The project's own password policy refused it: Supabase answers a breached
    // password with «found in a data breach», and a length or complexity rule
    // with «weak» or «at least». Those are the person's to fix, not a failure.
    const message = error.toLowerCase();
    const refusedByPolicy = ['weak', 'pwned', 'leaked', 'breach', 'at least', 'too short']
      .some((hint) => message.includes(hint));
    if (refusedByPolicy) return json({ error: 'password_weak' }, 422);
    console.error('password update failed', error);
    return json({ error: 'password_update_failed' }, 500);
  }

  await deps.stamp(userId);

  return json({ ok: true, password_set: true });
}

function realDeps(admin: any): SetPasswordDeps {
  return {
    rateLimit: (req) => guard(req, RATE_POLICIES['set-password']),

    async resolveUser(token) {
      const { data, error } = await admin.auth.getUser(token);
      if (error) return null;
      return data?.user?.id ?? null;
    },

    async updatePassword(userId, password) {
      const { error } = await admin.auth.admin.updateUserById(userId, { password });
      return { error: error?.message ?? null };
    },

    async stamp(userId) {
      const { error } = await admin
        .from('users')
        .update({ password_set_at: new Date().toISOString() })
        .eq('id', userId);
      // The password is set either way; the flag only drives the offer. Logged,
      // not fatal: telling the person it failed would be untrue.
      if (error) console.error('password_set_at stamp failed', error.message);
    },
  };
}

Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method !== 'POST') return json({ error: 'method_not_allowed' }, 405);

  const admin = createClient(
    Deno.env.get('SUPABASE_URL')!,
    Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,
  );

  try {
    return await handleSetPassword(req, realDeps(admin));
  } catch (error) {
    console.error('set-password failed', error);
    return json({ error: 'password_update_failed' }, 500);
  }
});
