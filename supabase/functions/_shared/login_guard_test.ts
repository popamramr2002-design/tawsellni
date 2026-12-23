import {
  clearFailures,
  createGuardStore,
  ipSubject,
  LOCK_SECONDS,
  lockoutBody,
  lockoutFor,
  OTP_MAX_FAILURES_IP,
  OTP_MAX_FAILURES_PHONE,
  PASSWORD_MAX_FAILURES_IP,
  PASSWORD_MAX_FAILURES_PHONE,
  phoneSubject,
  registerFailure,
  secondsUntil,
  WINDOW_SECONDS,
} from './login_guard.ts';
import { MemoryGuardStore } from './login_guard_memory.ts';

const assertEquals = (actual: unknown, expected: unknown): void => {
  const a = JSON.stringify(actual);
  const b = JSON.stringify(expected);
  if (a !== b) throw new Error(`expected ${b}, got ${a}`);
};

const assert = (condition: boolean, message: string): void => {
  if (!condition) throw new Error(message);
};

const passwordBudget = {
  maxPhoneFailures: PASSWORD_MAX_FAILURES_PHONE,
  maxIpFailures: PASSWORD_MAX_FAILURES_IP,
  lockSeconds: LOCK_SECONDS,
  windowSeconds: WINDOW_SECONDS,
};

Deno.test('five wrong passwords lock the number, the sixth is refused before a check', async () => {
  let now = Date.parse('2026-12-24T09:00:00Z');
  const store = new MemoryGuardStore(() => now);
  const subjects = [phoneSubject('201012345678'), ipSubject('41.0.0.1')];

  for (let attempt = 1; attempt <= 4; attempt++) {
    const decision = await registerFailure(store, 'password', subjects, passwordBudget);
    assertEquals(decision.locked, false);
    assertEquals(decision.attemptsLeft, PASSWORD_MAX_FAILURES_PHONE - attempt);
  }

  const fifth = await registerFailure(store, 'password', subjects, passwordBudget);
  assertEquals(fifth.locked, true);
  assertEquals(fifth.retryAfterSeconds, LOCK_SECONDS);
  assertEquals(fifth.attemptsLeft, 0);

  const lock = await lockoutFor(store, 'password', subjects);
  assert(lock !== null, 'the number was not locked after five failures');
  assertEquals(lock?.retryAfterSeconds, LOCK_SECONDS);

  // A sixth guess inside the lockout is still refused, and the lock is not
  // pushed further out by someone hammering it.
  await registerFailure(store, 'password', subjects, passwordBudget);
  const stillLocked = await lockoutFor(store, 'password', subjects);
  assertEquals(stillLocked?.retryAfterSeconds, LOCK_SECONDS);
});

Deno.test('the lockout ends when its fifteen minutes are up', async () => {
  let now = Date.parse('2026-12-24T09:00:00Z');
  const store = new MemoryGuardStore(() => now);
  const phone = phoneSubject('201012345678');

  for (let i = 0; i < PASSWORD_MAX_FAILURES_PHONE; i++) {
    await registerFailure(store, 'password', [phone], passwordBudget);
  }
  assertEquals((await lockoutFor(store, 'password', [phone]))?.retryAfterSeconds, LOCK_SECONDS);

  now += LOCK_SECONDS * 1000;
  assertEquals(await lockoutFor(store, 'password', [phone]), null);

  const after = await registerFailure(store, 'password', [phone], passwordBudget);
  assertEquals(after.locked, false);
  assertEquals(after.attemptsLeft, PASSWORD_MAX_FAILURES_PHONE - 1);
});

Deno.test('a success clears the number but not the IP', async () => {
  const store = new MemoryGuardStore(() => Date.parse('2026-12-24T09:00:00Z'));
  const phone = phoneSubject('201012345678');
  const ip = ipSubject('41.0.0.1');

  await registerFailure(store, 'password', [phone, ip], passwordBudget);
  await clearFailures(store, 'password', phone);

  const phoneRow = await store.block('password', phone);
  assertEquals(phoneRow.lockedUntil, null);
  // The IP counter is left alone: one honest sign-in behind a shared address
  // must not wipe a flood from the same address.
  assertEquals(store.rows.has(`password|${ip}`), true);
});

Deno.test('the IP locks even when each number stays under its own budget', async () => {
  const store = new MemoryGuardStore(() => Date.parse('2026-12-24T09:00:00Z'));
  const ip = ipSubject('41.0.0.1');

  let lastLocked = false;
  for (let i = 0; i < OTP_MAX_FAILURES_IP; i++) {
    const decision = await registerFailure(store, 'otp', [phoneSubject(`20100000${i}`), ip], {
      maxPhoneFailures: OTP_MAX_FAILURES_PHONE,
      maxIpFailures: OTP_MAX_FAILURES_IP,
      lockSeconds: LOCK_SECONDS,
      windowSeconds: WINDOW_SECONDS,
    });
    lastLocked = decision.locked;
  }
  assertEquals(lastLocked, true);
  assert((await lockoutFor(store, 'otp', [ip])) !== null, 'the IP never locked');
});

Deno.test('a locked code path does not lock the password path', async () => {
  const store = new MemoryGuardStore(() => Date.parse('2026-12-24T09:00:00Z'));
  const phone = phoneSubject('201012345678');

  for (let i = 0; i < OTP_MAX_FAILURES_PHONE; i++) {
    await registerFailure(store, 'otp', [phone], passwordBudget);
  }
  assert((await lockoutFor(store, 'otp', [phone])) !== null, 'otp did not lock');
  assertEquals(await lockoutFor(store, 'password', [phone]), null);
});

Deno.test('the refusal body carries the wait in seconds and no tries left', () => {
  const body = lockoutBody({ retryAfterSeconds: 900, lockedUntil: '2026-12-24T09:15:00Z' });
  assertEquals(body.error, 'too_many_attempts');
  assertEquals(body.retry_after, 900);
  assertEquals(body.attempts_left, 0);
  assertEquals(body.locked_until, '2026-12-24T09:15:00Z');
});

Deno.test('a wait is never negative and never zero while locked', () => {
  assertEquals(secondsUntil(null), 0);
  assertEquals(secondsUntil('2020-01-01T00:00:00Z', new Date('2026-01-01T00:00:00Z')), 0);
  assertEquals(secondsUntil('2026-01-01T00:00:10Z', new Date('2026-01-01T00:00:00Z')), 10);
});

Deno.test('a missing guard table is logged, not turned into an outage', async () => {
  const store = createGuardStore({
    rpc: () => Promise.resolve({ data: null, error: { message: 'relation does not exist' } }),
  });
  assertEquals(await store.block('password', phoneSubject('201012345678')), {
    lockedUntil: null,
    retryAfterSeconds: 0,
  });
  const row = await store.fail('password', phoneSubject('201012345678'), 5, 900, 900);
  assertEquals(row.lockedUntil, null);
  assertEquals(row.attemptsLeft, 5);
});
