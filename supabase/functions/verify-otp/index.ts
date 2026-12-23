// Supabase Edge Function: verify-otp
// Verifies the hashed 6-digit code and returns a real Supabase session for a
// synthetic phone-based account (`<digits>@phone.tawsellni.app`).
//
// The same function serves both delivery modes: a manual request (migration
// 20270104) is an ordinary `otp_requests` row with the same `sha256(phone:code:
// pepper)` hash, so nothing here distinguishes it from an automatic one. The row
// is single use (`consumed_at`, then the other live rows are dropped) and dies
// at `expires_at`, which the manual flow sets to ten minutes.
//
// Guessing is limited twice (migration 20270149):
//   * three wrong tries kill the code that was issued, so a stale code cannot be
//     worked on for the rest of its life;
//   * five wrong codes for one number in fifteen minutes — or twenty from one IP —
//     lock that subject for fifteen minutes, and the answer says how long to wait.
//     The counter is in `login_guard`, not in this function's memory, because a
//     cold start used to hand out a fresh budget: that is how eight wrong codes
//     were accepted in a row.
//
// The session is minted from a generated one-time link rather than from the
// account's password: an account that has chosen its own password (the point of
// `set-password`) would otherwise lock itself out of the code path. The old
// deterministic password is still tried as a fallback, for a project where the
// link path is unavailable.
//
// Deploy:  supabase functions deploy verify-otp
// Secrets: OTP_PEPPER, OTP_PASSWORD_SECRET, SUPABASE_URL, SUPABASE_ANON_KEY,
//          SUPABASE_SERVICE_ROLE_KEY
// deno-lint-ignore-file no-explicit-any
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

import {
  clearFailures,
  createGuardStore,
  ipSubject,
  LOCK_SECONDS,
  lockoutBody,
  lockoutFor,
  OTP_MAX_CODE_ATTEMPTS,
  OTP_MAX_FAILURES_IP,
  OTP_MAX_FAILURES_PHONE,
  phoneSubject,
  registerFailure,
  WINDOW_SECONDS,
  type FailureDecision,
  type GuardStore,
  type Lockout,
} from '../_shared/login_guard.ts';
import { hashOtpCode, isOtpCode, sha256Hex } from '../_shared/otp_code.ts';
import { normalisePhone, phoneEmail } from '../_shared/phone.ts';
import { clientIp } from '../_shared/rate_guard.ts';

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

/** The `otp_requests` row this function cares about. */
export interface CodeRow {
  id: string;
  attempts: number;
  expires_at: string;
  code_hash: string;
}

export type Precheck = 'locked' | 'no_code' | 'expired' | 'exhausted' | 'check';

/**
 * Everything that can refuse a code *without* looking at it.
 *
 * Kept pure and separate so the order is testable: a locked subject is refused
 * before a missing code is reported (no lockout state is leaked by a different
 * answer), a dead code is refused before an expired one, and only a live,
 * unlocked code reaches the comparison.
 */
export function precheckVerify(input: {
  code: CodeRow | null;
  lock: Lockout | null;
  now: Date;
  maxCodeAttempts?: number;
}): Precheck {
  if (input.lock) return 'locked';
  if (!input.code) return 'no_code';
  if (Date.parse(input.code.expires_at) < input.now.getTime()) return 'expired';
  if (input.code.attempts >= (input.maxCodeAttempts ?? OTP_MAX_CODE_ATTEMPTS)) return 'exhausted';
  return 'check';
}

/**
 * The answer to a wrong code, given how many tries it has had and what the
 * counter says about the number.
 *
 * A lockout wins over the per-code budget: the person is told to wait, not to ask
 * for another code they would be refused anyway.
 */
export function wrongCodeResponse(
  attempts: number,
  decision: FailureDecision,
  maxCodeAttempts: number = OTP_MAX_CODE_ATTEMPTS,
): { status: number; body: Record<string, unknown>; exhaustCode: boolean } {
  if (decision.locked) {
    return { status: 429, body: lockoutBody(decision), exhaustCode: true };
  }
  const codeAttemptsLeft = Math.max(0, maxCodeAttempts - attempts);
  if (codeAttemptsLeft === 0) {
    return {
      status: 400,
      body: { error: 'code_exhausted', code_attempts_left: 0, attempts_left: decision.attemptsLeft },
      exhaustCode: true,
    };
  }
  return {
    status: 401,
    body: {
      error: 'invalid_code',
      attempts_left: decision.attemptsLeft,
      code_attempts_left: codeAttemptsLeft,
    },
    exhaustCode: false,
  };
}

export interface SessionBody {
  access_token: string;
  refresh_token: string;
  expires_in?: number;
}

export interface VerifyDeps {
  guard: GuardStore;
  clientIp: (req: Request) => string;
  loadCode: (phone: string) => Promise<CodeRow | null>;
  saveAttempts: (id: string, attempts: number) => Promise<void>;
  consume: (id: string) => Promise<void>;
  dropLiveCodes: (phone: string) => Promise<void>;
  hash: (phone: string, code: string) => Promise<string>;
  /** Creates the account if needed and mints the session. */
  complete: (phone: string) => Promise<{ userId: string; session: SessionBody; isNew: boolean }>;
  loadUser: (userId: string) => Promise<Record<string, unknown> | null>;
  now?: () => Date;
}

/** The whole endpoint, with the database behind [VerifyDeps] so it can be driven in tests. */
export async function handleVerify(req: Request, deps: VerifyDeps): Promise<Response> {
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
  if (!phone || !isOtpCode(code)) return json({ error: 'invalid_input' }, 422);

  const now = deps.now ? deps.now() : new Date();
  const subjects = [phoneSubject(phone), ipSubject(deps.clientIp(req))];

  // The lock is read first and answers on its own: a locked number or address is
  // refused before any code is loaded, so the guesser learns nothing about
  // whether one exists and no lookup is spent on them.
  const lock = await lockoutFor(deps.guard, 'otp', subjects);
  if (lock) return json(lockoutBody(lock), 429);

  const row = await deps.loadCode(phone);
  const verdict = precheckVerify({ code: row, lock: null, now });

  if (verdict === 'no_code') return json({ error: 'no_code' }, 400);
  if (verdict === 'expired') return json({ error: 'expired' }, 400);
  if (verdict === 'exhausted') {
    // The code was already spent by wrong tries; make sure it cannot be used.
    await deps.consume(row!.id);
    return json({ error: 'code_exhausted', code_attempts_left: 0 }, 400);
  }

  const expected = await deps.hash(phone, code);
  if (expected !== row!.code_hash) {
    const attempts = row!.attempts + 1;
    await deps.saveAttempts(row!.id, attempts);

    const decision = await registerFailure(deps.guard, 'otp', subjects, {
      maxPhoneFailures: OTP_MAX_FAILURES_PHONE,
      maxIpFailures: OTP_MAX_FAILURES_IP,
      lockSeconds: LOCK_SECONDS,
      windowSeconds: WINDOW_SECONDS,
    }, now);

    const answer = wrongCodeResponse(attempts, decision);
    // A code that is finished is marked consumed, so waiting out a lockout never
    // hands back a code that has already been guessed at.
    if (answer.exhaustCode) await deps.consume(row!.id);
    return json(answer.body, answer.status);
  }

  await deps.consume(row!.id);
  await deps.dropLiveCodes(phone);
  // A correct code clears this number's counter; the IP's decays with its window.
  await clearFailures(deps.guard, 'otp', phoneSubject(phone));

  const completed = await deps.complete(phone);
  const profile = await deps.loadUser(completed.userId);
  const { password_set_at: passwordSetAt, ...rest } = (profile ?? {}) as Record<string, unknown>;

  // `password_set` is what the app asks before offering to choose one: an account
  // that has never chosen a password still signs in here, and the app asks for it
  // once it knows the person holds the number.
  return json({
    ok: true,
    session: {
      access_token: completed.session.access_token,
      refresh_token: completed.session.refresh_token,
      expires_in: completed.session.expires_in,
    },
    user: {
      id: completed.userId,
      phone,
      ...rest,
      password_set: passwordSetAt != null,
    },
    is_new: completed.isNew,
  });
}

// ---------------------------------------------------------------------------
// The real dependencies: Supabase Auth and the two tables.
// ---------------------------------------------------------------------------

function accountPassword(phone: string): Promise<string> {
  return sha256Hex(`${phone}:${Deno.env.get('OTP_PASSWORD_SECRET') ?? ''}:session`);
}

/**
 * A session for an existing account, without knowing its password.
 *
 * `generateLink` only *creates* a link — nothing is emailed — and the token is
 * exchanged here on the server for the session the app receives. This is the
 * piece that lets an account choose its own password and still sign in with a
 * code.
 */
async function mintSession(
  admin: any,
  email: string,
  phone: string,
): Promise<{ session: any; error: string | null }> {
  const link = await admin.auth.admin.generateLink({ type: 'magiclink', email });
  const tokenHash = link?.data?.properties?.hashed_token;
  const anonKey = Deno.env.get('SUPABASE_ANON_KEY') ?? '';
  if (!link?.error && tokenHash && anonKey) {
    const anon = createClient(Deno.env.get('SUPABASE_URL')!, anonKey, {
      auth: { persistSession: false },
    });
    const verified = await anon.auth.verifyOtp({ token_hash: tokenHash, type: 'magiclink' });
    if (!verified.error && verified.data?.session) {
      return { session: verified.data.session, error: null };
    }
    console.error('verifyOtp(token_hash) failed', verified.error?.message);
  } else if (link?.error) {
    console.error('generateLink failed', link.error.message);
  }

  const fallback = await admin.auth.signInWithPassword({
    email,
    password: await accountPassword(phone),
  });
  if (!fallback.error && fallback.data?.session) {
    console.error('session minted with the legacy account password');
    return { session: fallback.data.session, error: null };
  }
  console.error('sign-in fallback failed', fallback.error?.message);
  return { session: null, error: 'session_failed' };
}

function realDeps(admin: any): VerifyDeps {
  return {
    guard: createGuardStore(admin),
    clientIp,
    now: () => new Date(),
    hash: (phone, code) => hashOtpCode(phone, code, Deno.env.get('OTP_PEPPER') ?? ''),

    async loadCode(phone) {
      const { data } = await admin
        .from('otp_requests')
        .select('id, attempts, expires_at, code_hash')
        .eq('phone', phone)
        .is('consumed_at', null)
        .order('created_at', { ascending: false })
        .limit(1)
        .maybeSingle();
      return (data as CodeRow | null) ?? null;
    },

    async saveAttempts(id, attempts) {
      await admin.from('otp_requests').update({ attempts }).eq('id', id);
    },

    async consume(id) {
      await admin.from('otp_requests').update({ consumed_at: new Date().toISOString() }).eq('id', id);
    },

    async dropLiveCodes(phone) {
      await admin.from('otp_requests').delete().eq('phone', phone).is('consumed_at', null);
    },

    async complete(phone) {
      const email = phoneEmail(phone);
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
        throw new Error(`create user failed: ${createError.message}`);
      }
      if (!userId) {
        const { data: list } = await admin.auth.admin.listUsers();
        userId = list?.users?.find((u: any) => u.email === email || u.phone === phone)?.id;
      }
      if (!userId) throw new Error('account_failed');

      // Ensure a matching public.users row exists (the app also upserts on first run).
      await admin.from('users').upsert(
        { id: userId, phone, role: 'rider' },
        { onConflict: 'id', ignoreDuplicates: true },
      );
      await admin.from('wallets').upsert(
        { user_id: userId, balance: 0, currency: 'EGP' },
        { onConflict: 'user_id', ignoreDuplicates: true },
      );

      const minted = await mintSession(admin, email, phone);
      if (!minted.session) throw new Error(minted.error ?? 'session_failed');

      return {
        userId,
        session: {
          access_token: minted.session.access_token,
          refresh_token: minted.session.refresh_token,
          expires_in: minted.session.expires_in,
        },
        isNew: !!createError,
      };
    },

    async loadUser(userId) {
      const { data } = await admin
        .from('users')
        .select('role, name, phone, last_otp_channel, password_set_at')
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
    return await handleVerify(req, realDeps(admin));
  } catch (error) {
    console.error('verify-otp failed', error);
    return json({ error: 'account_failed' }, 500);
  }
});
