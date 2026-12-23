import { handleLogin, type LoginDeps, type LoginSession } from './index.ts';
import { MemoryGuardStore } from '../_shared/login_guard_memory.ts';
import {
  LOCK_SECONDS,
  PASSWORD_MAX_FAILURES_IP,
  PASSWORD_MAX_FAILURES_PHONE,
} from '../_shared/login_guard.ts';
import { phoneEmail } from '../_shared/phone.ts';

const assertEquals = (actual: unknown, expected: unknown): void => {
  const a = JSON.stringify(actual);
  const b = JSON.stringify(expected);
  if (a !== b) throw new Error(`expected ${b}, got ${a}`);
};

const assert = (condition: boolean, message: string): void => {
  if (!condition) throw new Error(message);
};

const NOW = Date.parse('2026-12-24T09:00:00Z');
const RIGHT = '48271930';

/** One account per phone, each remembering whether a password was chosen. */
class Fixture {
  store: MemoryGuardStore;
  accounts = new Map<string, { password: string | null }>();
  signInCalls = 0;
  ip = '41.0.0.1';

  constructor(store: MemoryGuardStore) {
    this.store = store;
  }

  addAccount(phone: string, password: string | null): void {
    this.accounts.set(phone, { password });
  }

  deps(overrides: Partial<LoginDeps> = {}): LoginDeps {
    return {
      rateLimit: () => Promise.resolve(null),
      guard: this.store,
      clientIp: () => this.ip,
      now: () => new Date(NOW),
      findProfile: (phone) => {
        const account = this.accounts.get(phone);
        if (!account) return Promise.resolve(null);
        return Promise.resolve({
          id: `user-${phone}`,
          phone,
          role: 'rider',
          name: 'عمرو',
          password_set_at: account.password === null ? null : '2026-12-24T08:00:00Z',
        });
      },
      signIn: (email, password) => {
        this.signInCalls++;
        const phone = email.replace('@phone.tawsellni.app', '');
        const account = this.accounts.get(phone);
        const ok = !!account && account.password !== null && account.password === password;
        const session: LoginSession | null = ok
          ? { access_token: 'access', refresh_token: 'refresh', expires_in: 3600 }
          : null;
        return Promise.resolve({
          session,
          userId: ok ? `user-${phone}` : null,
          error: ok ? null : 'Invalid login credentials',
        });
      },
      ensureProfile: (userId, phone) =>
        Promise.resolve({ id: userId, phone, role: 'rider', name: 'عمرو', password_set_at: NOW }),
      ...overrides,
    };
  }
}

function post(body: unknown, token?: string): Request {
  return new Request('https://example.test/login-with-password', {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
    },
    body: JSON.stringify(body),
  });
}

Deno.test('the right password signs in and clears the counter', async () => {
  const store = new MemoryGuardStore(() => NOW);
  const fixture = new Fixture(store);
  fixture.addAccount('201012345678', RIGHT);
  const deps = fixture.deps();

  // Two wrong tries first: the counter must not survive a success.
  await handleLogin(post({ phone: '01012345678', password: '11111111' }), deps);
  await handleLogin(post({ phone: '01012345678', password: '22222222' }), deps);

  const response = await handleLogin(post({ phone: '01012345678', password: RIGHT }), deps);
  const body = await response.json();

  assertEquals(response.status, 200);
  assertEquals(body.ok, true);
  assertEquals(body.session.access_token, 'access');
  assertEquals(body.user.password_set, true);
  assertEquals(store.rows.has('password|phone:201012345678'), false);
});

Deno.test('five wrong passwords lock the number, and the sixth is not even checked', async () => {
  const store = new MemoryGuardStore(() => NOW);
  const fixture = new Fixture(store);
  fixture.addAccount('201012345678', RIGHT);
  const deps = fixture.deps();

  const statuses: number[] = [];
  for (let i = 0; i < PASSWORD_MAX_FAILURES_PHONE; i++) {
    const response = await handleLogin(post({ phone: '01012345678', password: '00000001' }), deps);
    statuses.push(response.status);
    const body = await response.json();
    if (response.status === 401) {
      assertEquals(body.error, 'invalid_credentials');
      assertEquals(body.attempts_left, PASSWORD_MAX_FAILURES_PHONE - 1 - i);
    }
  }
  assertEquals(statuses.slice(0, 4), [401, 401, 401, 401]);
  assertEquals(statuses[4], 429);

  const callsBefore = fixture.signInCalls;
  const locked = await handleLogin(post({ phone: '01012345678', password: RIGHT }), deps);
  const body = await locked.json();

  assertEquals(locked.status, 429);
  assertEquals(body.error, 'too_many_attempts');
  assertEquals(body.retry_after, LOCK_SECONDS);
  assert(typeof body.locked_until === 'string', 'the answer must say when the lock ends');
  // Even the right password is refused while the lock is on, and nothing was
  // sent to Supabase to be checked.
  assertEquals(fixture.signInCalls, callsBefore);
});

Deno.test('an account with no password is told to use a code, and is not locked for asking', async () => {
  const store = new MemoryGuardStore(() => NOW);
  const fixture = new Fixture(store);
  fixture.addAccount('201012345678', null);
  const deps = fixture.deps();

  for (let i = 0; i < PASSWORD_MAX_FAILURES_PHONE + 2; i++) {
    const response = await handleLogin(post({ phone: '01012345678', password: '33333333' }), deps);
    assertEquals(response.status, 409);
    assertEquals(await response.json(), { error: 'password_not_set' });
  }
  assertEquals(fixture.signInCalls, 0);
  assertEquals(store.rows.size, 0);
});

Deno.test('a six-digit password is refused as the wrong shape, before any lookup', async () => {
  const store = new MemoryGuardStore(() => NOW);
  const fixture = new Fixture(store);
  fixture.addAccount('201012345678', '482719');
  const deps = fixture.deps();

  const response = await handleLogin(post({ phone: '01012345678', password: '482719' }), deps);
  assertEquals(response.status, 422);
  assertEquals(await response.json(), { error: 'invalid_input' });
  assertEquals(fixture.signInCalls, 0);
});

Deno.test('one address guessing across many numbers is stopped by the IP budget', async () => {
  const store = new MemoryGuardStore(() => NOW);
  const fixture = new Fixture(store);
  const deps = fixture.deps();

  let lockedAt = 0;
  for (let i = 0; i < PASSWORD_MAX_FAILURES_IP; i++) {
    const phone = `2010000${String(i).padStart(5, '0')}`;
    const response = await handleLogin(post({ phone, password: '44444444' }), deps);
    if (response.status === 429) {
      lockedAt = i + 1;
      break;
    }
  }
  assertEquals(lockedAt, PASSWORD_MAX_FAILURES_IP);

  const after = await handleLogin(post({ phone: '201099999999', password: '44444444' }), deps);
  assertEquals(after.status, 429);
});

Deno.test('the per-IP throttle answers first and stops everything behind it', async () => {
  const store = new MemoryGuardStore(() => NOW);
  const fixture = new Fixture(store);
  fixture.addAccount('201012345678', RIGHT);
  const deps = fixture.deps({
    rateLimit: () =>
      Promise.resolve(
        new Response(JSON.stringify({ error: 'rate_limited', retry_after: 60 }), { status: 429 }),
      ),
  });

  const response = await handleLogin(post({ phone: '01012345678', password: RIGHT }), deps);
  assertEquals(response.status, 429);
  assertEquals(fixture.signInCalls, 0);
});

Deno.test('a profile that is missing gets one written after a successful sign-in', async () => {
  const store = new MemoryGuardStore(() => NOW);
  const fixture = new Fixture(store);
  // The Auth account exists (it can sign in) but the profile row does not.
  fixture.accounts.set('201012345678', { password: RIGHT });
  let ensured = 0;
  const deps = fixture.deps({
    findProfile: () => Promise.resolve(null),
    ensureProfile: (userId, phone) => {
      ensured++;
      return Promise.resolve({ id: userId, phone, role: 'rider', password_set_at: NOW });
    },
  });

  const response = await handleLogin(post({ phone: '01012345678', password: RIGHT }), deps);
  assertEquals(response.status, 200);
  assertEquals(ensured, 1);
});

Deno.test('the account email is the number at the reserved domain', () => {
  assertEquals(phoneEmail('201012345678'), '201012345678@phone.tawsellni.app');
});
