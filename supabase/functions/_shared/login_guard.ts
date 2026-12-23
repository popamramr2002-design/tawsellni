// Wrong passwords and wrong codes are counted in the database, not in memory.
//
// The Edge Functions are stateless and cold-start freely, so a counter held in a
// Map resets — which is how eight wrong codes in a row were accepted. The
// counters live in `public.login_guard` (migration 20270149) and every transition
// is one SECURITY DEFINER function, so two parallel guesses cannot both read
// "four failures".
//
// Two subjects are counted for every attempt: the phone number and the client
// IP. The number stops someone guessing at one account; the IP stops someone
// cycling numbers from one machine. A correct secret clears the number and
// leaves the IP to decay with its window, because an IP is often a whole
// building behind one NAT and one honest sign-in must not wipe a flood.

export type GuardKind = 'password' | 'otp';

/** Wrong passwords allowed per number inside one window. */
export const PASSWORD_MAX_FAILURES_PHONE = 5;
/** Wrong passwords allowed per IP inside one window. */
export const PASSWORD_MAX_FAILURES_IP = 20;
/** Wrong codes allowed per number inside one window. */
export const OTP_MAX_FAILURES_PHONE = 5;
/** Wrong codes allowed per IP inside one window. */
export const OTP_MAX_FAILURES_IP = 20;
/** How long a locked subject waits. Fifteen minutes, said in minutes on screen. */
export const LOCK_SECONDS = 900;
/** The window the failures are counted in. Also fifteen minutes. */
export const WINDOW_SECONDS = 900;
/**
 * Wrong tries against one *issued code*. Lower than the per-number budget on
 * purpose: after three misses the code dies and a fresh one has to be asked for,
 * so a stale code cannot be worked on for the rest of its life.
 */
export const OTP_MAX_CODE_ATTEMPTS = 3;

export interface GuardRow {
  failures: number;
  lockedUntil: string | null;
  retryAfterSeconds: number;
  attemptsLeft: number;
}

/** The three database calls, as an interface so the tests need no database. */
export interface GuardStore {
  block(kind: GuardKind, subject: string): Promise<{ lockedUntil: string | null; retryAfterSeconds: number }>;
  fail(
    kind: GuardKind,
    subject: string,
    maxFailures: number,
    lockSeconds: number,
    windowSeconds: number,
  ): Promise<GuardRow>;
  clear(kind: GuardKind, subject: string): Promise<void>;
}

export interface Lockout {
  retryAfterSeconds: number;
  lockedUntil: string | null;
}

export interface FailureDecision {
  locked: boolean;
  retryAfterSeconds: number;
  lockedUntil: string | null;
  /** Tries left on the person's own number — the number the screen says out loud. */
  attemptsLeft: number;
}

export function phoneSubject(phone: string): string {
  return `phone:${phone}`;
}

export function ipSubject(ip: string): string {
  return `ip:${ip || 'unknown'}`;
}

/** Whole seconds between now and a timestamp, never negative. */
export function secondsUntil(lockedUntil: string | null, now: Date = new Date()): number {
  if (!lockedUntil) return 0;
  const at = Date.parse(lockedUntil);
  if (!Number.isFinite(at)) return 0;
  return Math.max(0, Math.ceil((at - now.getTime()) / 1000));
}

/**
 * The longest lockout in force across the subjects, or null.
 *
 * Read before the secret is checked: a locked subject is refused without
 * spending a database lookup on the code and without telling the guesser
 * whether the number exists.
 */
export async function lockoutFor(
  store: GuardStore,
  kind: GuardKind,
  subjects: string[],
): Promise<Lockout | null> {
  let worst: Lockout | null = null;
  for (const subject of subjects) {
    const state = await store.block(kind, subject);
    // The database computes the wait with its own clock; prefer it, and only
    // fall back to arithmetic when a store returns a bare timestamp.
    const wait = state.retryAfterSeconds > 0
      ? state.retryAfterSeconds
      : secondsUntil(state.lockedUntil);
    if (!state.lockedUntil || wait <= 0) continue;
    if (!worst || wait > worst.retryAfterSeconds) {
      worst = { retryAfterSeconds: wait, lockedUntil: state.lockedUntil };
    }
  }
  return worst;
}

/**
 * Count one wrong secret against every subject and answer what to say.
 *
 * The phone is counted first and its `attempts_left` is what the screen shows;
 * the IP is counted too, so one machine cannot walk through a list of numbers.
 */
export async function registerFailure(
  store: GuardStore,
  kind: GuardKind,
  subjects: string[],
  budget: { maxPhoneFailures: number; maxIpFailures: number; lockSeconds: number; windowSeconds: number },
  now: Date = new Date(),
): Promise<FailureDecision> {
  let worstWait = 0;
  let worstLockedUntil: string | null = null;
  let attemptsLeft = 0;

  for (let index = 0; index < subjects.length; index++) {
    const max = index === 0 ? budget.maxPhoneFailures : budget.maxIpFailures;
    const row = await store.fail(kind, subjects[index], max, budget.lockSeconds, budget.windowSeconds);
    if (index === 0) attemptsLeft = row.attemptsLeft;
    const wait = row.retryAfterSeconds > 0 ? row.retryAfterSeconds : secondsUntil(row.lockedUntil, now);
    if (row.lockedUntil && wait > worstWait) {
      worstWait = wait;
      worstLockedUntil = row.lockedUntil;
    }
  }

  return {
    locked: worstWait > 0,
    retryAfterSeconds: worstWait,
    lockedUntil: worstLockedUntil,
    attemptsLeft: worstWait > 0 ? 0 : attemptsLeft,
  };
}

/** A correct secret clears the number's counter; the IP decays on its own. */
export async function clearFailures(store: GuardStore, kind: GuardKind, subject: string): Promise<void> {
  await store.clear(kind, subject);
}

/** The JSON body every refused attempt answers with. */
export function lockoutBody(lock: Lockout | FailureDecision): Record<string, unknown> {
  return {
    error: 'too_many_attempts',
    retry_after: Math.max(1, Math.round(lock.retryAfterSeconds)),
    locked_until: lock.lockedUntil,
    ...('attemptsLeft' in lock && !lock.locked ? { attempts_left: lock.attemptsLeft } : { attempts_left: 0 }),
  };
}

/** Minimal shape of the Supabase client this module needs. */
export interface RpcClient {
  rpc(name: string, args?: Record<string, unknown>): Promise<{ data: unknown; error: { message: string } | null }>;
}

function firstRow(data: unknown): Record<string, unknown> {
  if (Array.isArray(data)) return (data[0] ?? {}) as Record<string, unknown>;
  if (data && typeof data === 'object') return data as Record<string, unknown>;
  return {};
}

function numberOr(value: unknown, fallback: number): number {
  const parsed = typeof value === 'number' ? value : Number(value);
  return Number.isFinite(parsed) ? parsed : fallback;
}

/**
 * The database behind [GuardStore].
 *
 * A failed RPC is not swallowed into "allowed" silently: it is logged, and the
 * caller keeps working, because a missing migration must not become an outage at
 * the sign-in screen. Deploy order closes that hole — migration 20270149 first,
 * then the functions — and `docs/PASSWORD_LOGIN.md` says so out loud.
 */
export function createGuardStore(client: RpcClient): GuardStore {
  return {
    async block(kind, subject) {
      const { data, error } = await client.rpc('login_guard_block', {
        p_kind: kind,
        p_subject: subject,
      });
      if (error) {
        console.error('login_guard_block failed', error.message);
        return { lockedUntil: null, retryAfterSeconds: 0 };
      }
      const row = firstRow(data);
      return {
        lockedUntil: (row.locked_until as string | null) ?? null,
        retryAfterSeconds: numberOr(row.retry_after_seconds, 0),
      };
    },

    async fail(kind, subject, maxFailures, lockSeconds, windowSeconds) {
      const { data, error } = await client.rpc('login_guard_fail', {
        p_kind: kind,
        p_subject: subject,
        p_max_failures: maxFailures,
        p_lock_seconds: lockSeconds,
        p_window_seconds: windowSeconds,
      });
      if (error) {
        console.error('login_guard_fail failed', error.message);
        return { failures: 0, lockedUntil: null, retryAfterSeconds: 0, attemptsLeft: maxFailures };
      }
      const row = firstRow(data);
      return {
        failures: numberOr(row.failures, 0),
        lockedUntil: (row.locked_until as string | null) ?? null,
        retryAfterSeconds: numberOr(row.retry_after_seconds, 0),
        attemptsLeft: numberOr(row.attempts_left, 0),
      };
    },

    async clear(kind, subject) {
      const { error } = await client.rpc('login_guard_clear', {
        p_kind: kind,
        p_subject: subject,
      });
      if (error) console.error('login_guard_clear failed', error.message);
    },
  };
}
