import {
  handleVerify,
  precheckVerify,
  wrongCodeResponse,
  type CodeRow,
  type SessionBody,
  type VerifyDeps,
} from './index.ts';
import { MemoryGuardStore } from '../_shared/login_guard_memory.ts';
import { LOCK_SECONDS, OTP_MAX_FAILURES_PHONE } from '../_shared/login_guard.ts';
import { hashOtpCode } from '../_shared/otp_code.ts';

const assertEquals = (actual: unknown, expected: unknown): void => {
  const a = JSON.stringify(actual);
  const b = JSON.stringify(expected);
  if (a !== b) throw new Error(`expected ${b}, got ${a}`);
};

const assert = (condition: boolean, message: string): void => {
  if (!condition) throw new Error(message);
};

const PHONE = '201012345678';
const PEPPER = 'pepper';
const NOW = Date.parse('2026-12-24T09:00:00Z');

/** One live code row per number, replaced when a new code is asked for. */
class Fixture {
  row: CodeRow | null = null;
  consumed: string[] = [];
  dropped: string[] = [];
  hashCalls = 0;
  completes = 0;
  passwordSet = false;

  store: MemoryGuardStore;

  constructor(store: MemoryGuardStore) {
    this.store = store;
  }

  async issue(code: string): Promise<void> {
    this.row = {
      id: `code-${Math.random().toString(36).slice(2)}`,
      attempts: 0,
      expires_at: new Date(NOW + 5 * 60_000).toISOString(),
      code_hash: await hashOtpCode(PHONE, code, PEPPER),
    };
  }

  deps(): VerifyDeps {
    return {
      guard: this.store,
      clientIp: () => '41.0.0.1',
      now: () => new Date(NOW),
      hash: (phone, code) => {
        this.hashCalls++;
        return hashOtpCode(phone, code, PEPPER);
      },
      loadCode: () => Promise.resolve(this.row),
      saveAttempts: (id, attempts) => {
        if (this.row && this.row.id === id) this.row.attempts = attempts;
        return Promise.resolve();
      },
      consume: (id) => {
        this.consumed.push(id);
        if (this.row && this.row.id === id) this.row = null;
        return Promise.resolve();
      },
      dropLiveCodes: (phone) => {
        this.dropped.push(phone);
        this.row = null;
        return Promise.resolve();
      },
      complete: (phone) => {
        this.completes++;
        const session: SessionBody = {
          access_token: 'access-token',
          refresh_token: 'refresh-token',
          expires_in: 3600,
        };
        return Promise.resolve({ userId: `user-${phone}`, session, isNew: true });
      },
      loadUser: () =>
        Promise.resolve({
          role: 'rider',
          name: 'عمرو',
          phone: PHONE,
          last_otp_channel: 'whatsapp',
          password_set_at: this.passwordSet ? '2026-12-24T08:00:00Z' : null,
        }),
    };
  }
}

function post(body: unknown): Request {
  return new Request('https://example.test/verify-otp', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(body),
  });
}

Deno.test('eight wrong codes in a row: the sixth onwards is refused, not checked', async () => {
  const store = new MemoryGuardStore(() => NOW);
  const fixture = new Fixture(store);
  const deps = fixture.deps();

  const statuses: number[] = [];
  // The attack from the review: ask for a code, guess three times, ask again.
  // Three wrong tries spend one code, so the guesser must keep asking — and the
  // number's own budget is what finally stops it.
  for (let attempt = 1; attempt <= 8; attempt++) {
    if (!fixture.row) await fixture.issue('999999');
    const response = await handleVerify(post({ phone: '01012345678', code: '000000' }), deps);
    statuses.push(response.status);
  }

  // 1-3: wrong code. 4: a fresh code, wrong again. 5: the number's fifth failure
  // locks it, and the answer is the lockout with the wait. 6-8: refused before
  // the code is even loaded.
  assertEquals(statuses.slice(0, 4), [401, 401, 400, 401]);
  assertEquals(statuses.slice(4), [429, 429, 429, 429]);

  const locked = await handleVerify(post({ phone: '01012345678', code: '000000' }), deps);
  const body = await locked.json();
  assertEquals(locked.status, 429);
  assertEquals(body.error, 'too_many_attempts');
  assertEquals(body.retry_after, LOCK_SECONDS);
  assert(typeof body.locked_until === 'string', 'the lockout must carry its end time');
  assertEquals(fixture.completes, 0);
});

Deno.test('the sixth attempt is refused without hashing or loading a code', async () => {
  const store = new MemoryGuardStore(() => NOW);
  const fixture = new Fixture(store);

  for (let i = 0; i < OTP_MAX_FAILURES_PHONE; i++) {
    await fixture.issue('999999');
    await handleVerify(post({ phone: '01012345678', code: '000000' }), fixture.deps());
  }

  const hashCallsBefore = fixture.hashCalls;
  let loaded = 0;
  const deps = { ...fixture.deps(), loadCode: () => { loaded++; return Promise.resolve(fixture.row); } };
  const response = await handleVerify(post({ phone: '01012345678', code: '999999' }), deps);

  assertEquals(response.status, 429);
  assertEquals(fixture.hashCalls, hashCallsBefore);
  assertEquals(loaded, 0);
});

Deno.test('a correct code signs in and clears the number counter', async () => {
  const store = new MemoryGuardStore(() => NOW);
  const fixture = new Fixture(store);

  // Two wrong tries first, then the right code.
  await fixture.issue('123456');
  await handleVerify(post({ phone: '01012345678', code: '000000' }), fixture.deps());
  await handleVerify(post({ phone: '01012345678', code: '000001' }), fixture.deps());

  const response = await handleVerify(post({ phone: '01012345678', code: '123456' }), fixture.deps());
  const body = await response.json();

  assertEquals(response.status, 200);
  assertEquals(body.ok, true);
  assertEquals(body.session.access_token, 'access-token');
  assertEquals(body.user.password_set, false);
  assertEquals(body.is_new, true);
  assertEquals(fixture.consumed.length, 1);

  const counter = await store.block('otp', 'phone:201012345678');
  assertEquals(counter.lockedUntil, null);
  assertEquals(store.rows.has('otp|phone:201012345678'), false);
});

Deno.test('an account that has chosen a password says so', async () => {
  const store = new MemoryGuardStore(() => NOW);
  const fixture = new Fixture(store);
  fixture.passwordSet = true;
  await fixture.issue('123456');

  const response = await handleVerify(post({ phone: '01012345678', code: '123456' }), fixture.deps());
  const body = await response.json();
  assertEquals(body.user.password_set, true);
});

Deno.test('a four-digit code is no longer accepted at all', async () => {
  const store = new MemoryGuardStore(() => NOW);
  const fixture = new Fixture(store);
  await fixture.issue('123456');

  const response = await handleVerify(post({ phone: '01012345678', code: '1234' }), fixture.deps());
  assertEquals(response.status, 422);
  assertEquals(await response.json(), { error: 'invalid_input' });
  assertEquals(fixture.hashCalls, 0);
});

Deno.test('no code, an expired code, and a spent code each say what happened', async () => {
  const store = new MemoryGuardStore(() => NOW);
  const fixture = new Fixture(store);
  const deps = fixture.deps();

  assertEquals((await handleVerify(post({ phone: '01012345678', code: '123456' }), deps)).status, 400);
  assertEquals(await (await handleVerify(post({ phone: '01012345678', code: '123456' }), deps)).json(), {
    error: 'no_code',
  });

  await fixture.issue('123456');
  fixture.row!.expires_at = new Date(NOW - 1000).toISOString();
  assertEquals(await (await handleVerify(post({ phone: '01012345678', code: '123456' }), deps)).json(), {
    error: 'expired',
  });

  await fixture.issue('123456');
  fixture.row!.attempts = 3;
  assertEquals(await (await handleVerify(post({ phone: '01012345678', code: '123456' }), deps)).json(), {
    error: 'code_exhausted',
    code_attempts_left: 0,
  });
});

Deno.test('the precheck order: locked, then no code, then expired, then spent', () => {
  const live: CodeRow = { id: 'a', attempts: 0, expires_at: new Date(NOW + 1000).toISOString(), code_hash: 'x' };
  const lock = { retryAfterSeconds: 900, lockedUntil: new Date(NOW + 900_000).toISOString() };

  assertEquals(precheckVerify({ code: live, lock, now: new Date(NOW) }), 'locked');
  assertEquals(precheckVerify({ code: null, lock: null, now: new Date(NOW) }), 'no_code');
  assertEquals(
    precheckVerify({ code: { ...live, expires_at: new Date(NOW - 1).toISOString() }, lock: null, now: new Date(NOW) }),
    'expired',
  );
  assertEquals(precheckVerify({ code: { ...live, attempts: 3 }, lock: null, now: new Date(NOW) }), 'exhausted');
  assertEquals(precheckVerify({ code: live, lock: null, now: new Date(NOW) }), 'check');
});

Deno.test('a wrong code reports the tries left on the code and on the number', () => {
  const answer = wrongCodeResponse(1, { locked: false, retryAfterSeconds: 0, lockedUntil: null, attemptsLeft: 4 });
  assertEquals(answer.status, 401);
  assertEquals(answer.body, { error: 'invalid_code', attempts_left: 4, code_attempts_left: 2 });
  assertEquals(answer.exhaustCode, false);

  const last = wrongCodeResponse(3, { locked: false, retryAfterSeconds: 0, lockedUntil: null, attemptsLeft: 2 });
  assertEquals(last.status, 400);
  assertEquals(last.exhaustCode, true);
});
