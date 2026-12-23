import { handleSetPassword, type SetPasswordDeps } from './index.ts';

const assertEquals = (actual: unknown, expected: unknown): void => {
  const a = JSON.stringify(actual);
  const b = JSON.stringify(expected);
  if (a !== b) throw new Error(`expected ${b}, got ${a}`);
};

interface Recorder {
  updates: Array<{ userId: string; password: string }>;
  stamps: string[];
}

function deps(
  options: { userId?: string | null; updateError?: string | null; rateLimited?: boolean } = {},
): { deps: SetPasswordDeps; recorder: Recorder } {
  const recorder: Recorder = { updates: [], stamps: [] };
  const built: SetPasswordDeps = {
    rateLimit: () =>
      Promise.resolve(
        options.rateLimited
          ? new Response(JSON.stringify({ error: 'rate_limited', retry_after: 60 }), { status: 429 })
          : null,
      ),
    resolveUser: () => Promise.resolve(options.userId === undefined ? 'user-1' : options.userId),
    updatePassword: (userId, password) => {
      recorder.updates.push({ userId, password });
      return Promise.resolve({ error: options.updateError ?? null });
    },
    stamp: (userId) => {
      recorder.stamps.push(userId);
      return Promise.resolve();
    },
  };
  return { deps: built, recorder };
}

function post(body: unknown, token?: string): Request {
  return new Request('https://example.test/set-password', {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      ...(token === undefined ? { Authorization: 'Bearer good-token' } : token ? { Authorization: `Bearer ${token}` } : {}),
    },
    body: JSON.stringify(body),
  });
}

Deno.test('eight digits are saved and the account is marked as having a password', async () => {
  const { deps: d, recorder } = deps();
  const response = await handleSetPassword(post({ password: '48271930' }), d);

  assertEquals(response.status, 200);
  assertEquals(await response.json(), { ok: true, password_set: true });
  assertEquals(recorder.updates, [{ userId: 'user-1', password: '48271930' }]);
  assertEquals(recorder.stamps, ['user-1']);
});

Deno.test('six digits are refused: the password is eight, the code is six', async () => {
  const { deps: d, recorder } = deps();
  const response = await handleSetPassword(post({ password: '482719' }), d);

  assertEquals(response.status, 422);
  assertEquals(await response.json(), { error: 'password_shape', length: 8 });
  assertEquals(recorder.updates.length, 0);
});

Deno.test('a repeated digit or a straight run is refused by name', async () => {
  const { deps: d, recorder } = deps();

  const repeated = await handleSetPassword(post({ password: '00000000' }), d);
  assertEquals(repeated.status, 422);
  assertEquals(await repeated.json(), { error: 'password_repeated' });

  const sequence = await handleSetPassword(post({ password: '12345678' }), d);
  assertEquals(sequence.status, 422);
  assertEquals(await sequence.json(), { error: 'password_sequence' });

  const backwards = await handleSetPassword(post({ password: '87654321' }), d);
  assertEquals(await backwards.json(), { error: 'password_sequence' });

  assertEquals(recorder.updates.length, 0);
});

Deno.test('no session, or a session that is not one, changes nothing', async () => {
  const anonymous = await handleSetPassword(post({ password: '48271930' }, ''), deps().deps);
  assertEquals(anonymous.status, 401);
  assertEquals(await anonymous.json(), { error: 'not_authenticated' });

  const unknown = await handleSetPassword(post({ password: '48271930' }), deps({ userId: null }).deps);
  assertEquals(unknown.status, 401);
});

Deno.test('the project policy refusing a password is reported as such, and nothing is stamped', async () => {
  const { deps: d, recorder } = deps({ updateError: 'Password has been found in a data breach' });
  const response = await handleSetPassword(post({ password: '48271930' }), d);

  assertEquals(response.status, 422);
  assertEquals(await response.json(), { error: 'password_weak' });
  assertEquals(recorder.stamps.length, 0);
});

Deno.test('a backend failure is not reported as success', async () => {
  const { deps: d, recorder } = deps({ updateError: 'connection reset' });
  const response = await handleSetPassword(post({ password: '48271930' }), d);

  assertEquals(response.status, 500);
  assertEquals(await response.json(), { error: 'password_update_failed' });
  assertEquals(recorder.stamps.length, 0);
});

Deno.test('the per-IP throttle answers before the token is even read', async () => {
  const { deps: d, recorder } = deps({ rateLimited: true });
  const response = await handleSetPassword(post({ password: '48271930' }), d);
  assertEquals(response.status, 429);
  assertEquals(recorder.updates.length, 0);
});
