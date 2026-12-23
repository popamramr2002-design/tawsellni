// Supabase Edge Function: login-with-password
//
// Phone number + password sign-in.
//
// Supabase Auth has no phone-and-password grant: it signs in with an email, a
// phone+OTP, or a provider. Every phone account here is therefore an Auth user
// whose email is the number at a reserved domain (`phone.tawsellni.app`), and the
// person's password is *that account's* password — hashed and checked by
// Supabase Auth (bcrypt in `auth.users.encrypted_password`). Nothing about a
// password is stored by this project, and no session mechanism is invented here:
// this function does the phone→email mapping the client cannot be trusted with,
// puts the attempt behind the lockout, and hands back the session Supabase
// issues.
//
// The lockout is the reason this is a function rather than a direct
// `signInWithPassword` from the app: the app cannot be the thing that decides how
// many guesses are allowed.
//
// Deploy:  supabase functions deploy login-with-password
// Secrets: SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY (plus the migration 20270149
//          functions `login_guard_*`, which this calls)
// Body:    { "phone": "01012345678", "password": "48271930" }
// Reply:   { ok, session: {access_token, refresh_token, expires_in}, user }
// deno-lint-ignore-file no-explicit-any
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

import {
  clearFailures,
  createGuardStore,
  ipSubject,
  LOCK_SECONDS,
  lockoutBody,
  lockoutFor,
  PASSWORD_MAX_FAILURES_IP,
  PASSWORD_MAX_FAILURES_PHONE,
  phoneSubject,
  registerFailure,
  WINDOW_SECONDS,
  type GuardStore,
} from '../_shared/login_guard.ts';
import { isPasswordShape, normalisePhone, phoneEmail } from '../_shared/phone.ts';
import { clientIp, guard, RATE_POLICIES } from '../_shared/rate_guard.ts';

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

/** The profile columns the app reads back after a sign-in. */
const PROFILE_COLUMNS = 'id, phone, role, name, photo_url, last_otp_channel, password_set_at';

export interface LoginSession {
  access_token: string;
  refresh_token: string;
  expires_in?: number;
}

export interface LoginDeps {
  /** The per-IP budget, before anything else runs. */
  rateLimit: (req: Request) => Promise<Response | null>;
  guard: GuardStore;
  clientIp: (req: Request) => string;
  findProfile: (phone: string) => Promise<Record<string, unknown> | null>;
  signIn: (
    email: string,
    password: string,
  ) => Promise<{ session: LoginSession | null; userId: string | null; error: string | null }>;
  ensureProfile: (userId: string, phone: string) => Promise<Record<string, unknown> | null>;
  now?: () => Date;
}

/** The whole endpoint, with Supabase behind [LoginDeps] so it can be driven in tests. */
export async function handleLogin(req: Request, deps: LoginDeps): Promise<Response> {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method !== 'POST') return json({ error: 'method_not_allowed' }, 405);

  // Ten attempts a minute from one address, before the durable counter is asked.
  const blocked = await deps.rateLimit(req);
  if (blocked) return blocked;

  let payload: { phone?: string; password?: string };
  try {
    payload = await req.json();
  } catch {
    return json({ error: 'invalid_json' }, 400);
  }

  const phone = normalisePhone(payload.phone ?? '');
  const password = payload.password ?? '';
  // The shape is checked before the lockout so a malformed request cannot spend
  // somebody's budget, and it says nothing about whether the number exists.
  if (!phone || !isPasswordShape(password)) return json({ error: 'invalid_input' }, 422);

  const now = deps.now ? deps.now() : new Date();
  const subjects = [phoneSubject(phone), ipSubject(deps.clientIp(req))];

  const lock = await lockoutFor(deps.guard, 'password', subjects);
  if (lock) return json(lockoutBody(lock), 429);

  // The public profile row carries the phone; the Auth user carries the password.
  const profile = await deps.findProfile(phone);

  // An account with no password is not a wrong guess: it is a person who has
  // never chosen one, and the app answers that by offering the code path. It is
  // not counted as a failure, so asking twice does not lock anything.
  if (profile && profile.password_set_at == null) {
    return json({ error: 'password_not_set' }, 409);
  }

  const signed = await deps.signIn(phoneEmail(phone), password);

  if (!signed.session) {
    const decision = await registerFailure(
      deps.guard,
      'password',
      subjects,
      {
        maxPhoneFailures: PASSWORD_MAX_FAILURES_PHONE,
        maxIpFailures: PASSWORD_MAX_FAILURES_IP,
        lockSeconds: LOCK_SECONDS,
        windowSeconds: WINDOW_SECONDS,
      },
      now,
    );
    if (decision.locked) return json(lockoutBody(decision), 429);
    return json({ error: 'invalid_credentials', attempts_left: decision.attemptsLeft }, 401);
  }

  await clearFailures(deps.guard, 'password', phoneSubject(phone));

  // The profile row is written by verify-otp on first sign-in; an account that
  // somehow has none gets one now so the app has a role to route on.
  let user = profile;
  if (!user) {
    if (!signed.userId) return json({ error: 'account_failed' }, 500);
    user = await deps.ensureProfile(signed.userId, phone);
  }

  const { password_set_at: passwordSetAt, ...rest } = (user ?? {}) as Record<string, unknown>;

  return json({
    ok: true,
    session: {
      access_token: signed.session.access_token,
      refresh_token: signed.session.refresh_token,
      expires_in: signed.session.expires_in,
    },
    user: { ...rest, phone, password_set: passwordSetAt != null },
  });
}

// ---------------------------------------------------------------------------
// The real dependencies.
// ---------------------------------------------------------------------------

function realDeps(admin: any): LoginDeps {
  return {
    rateLimit: (req) => guard(req, RATE_POLICIES['login-password']),
    guard: createGuardStore(admin),
    clientIp,
    now: () => new Date(),

    async findProfile(phone) {
      // Both spellings of the number are accepted because an account created
      // before the number was normalised may still hold the local form.
      const local = phone.startsWith('20') ? `0${phone.slice(2)}` : phone;
      const { data } = await admin
        .from('users')
        .select(PROFILE_COLUMNS)
        .in('phone', [phone, local])
        .limit(1)
        .maybeSingle();
      return (data as Record<string, unknown> | null) ?? null;
    },

    async signIn(email, password) {
      const { data, error } = await admin.auth.signInWithPassword({ email, password });
      if (error || !data?.session) return { session: null, userId: null, error: error?.message ?? 'no_session' };
      return {
        session: {
          access_token: data.session.access_token,
          refresh_token: data.session.refresh_token,
          expires_in: data.session.expires_in,
        },
        userId: data.user?.id ?? null,
        error: null,
      };
    },

    async ensureProfile(userId, phone) {
      await admin.from('users').upsert(
        { id: userId, phone, role: 'rider' },
        { onConflict: 'id', ignoreDuplicates: true },
      );
      const { data } = await admin
        .from('users')
        .select(PROFILE_COLUMNS)
        .eq('id', userId)
        .maybeSingle();
      return (data as Record<string, unknown> | null) ?? null;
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
    return await handleLogin(req, realDeps(admin));
  } catch (error) {
    console.error('login-with-password failed', error);
    return json({ error: 'login_failed' }, 500);
  }
});
