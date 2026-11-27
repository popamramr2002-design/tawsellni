import { rateLimit, rateLimitKey, tooManyRequests, type RateStore } from './rate_limit.ts';

const assertEquals = (actual: unknown, expected: unknown): void => {
  const a = JSON.stringify(actual);
  const b = JSON.stringify(expected);
  if (a !== b) throw new Error(`expected ${b}, got ${a}`);
};

class FakeStore implements RateStore {
  counts = new Map<string, number>();
  expires: Array<[string, number]> = [];

  incr(key: string): Promise<number> {
    const next = (this.counts.get(key) ?? 0) + 1;
    this.counts.set(key, next);
    return Promise.resolve(next);
  }

  expire(key: string, seconds: number): Promise<unknown> {
    this.expires.push([key, seconds]);
    return Promise.resolve(1);
  }
}

Deno.test('allows up to the limit and blocks the next call', async () => {
  const store = new FakeStore();
  for (let i = 0; i < 3; i++) {
    const result = await rateLimit(store, 'rl:validate-pin:u1', 3, 60);
    assertEquals(result.ok, true);
  }
  const blocked = await rateLimit(store, 'rl:validate-pin:u1', 3, 60);
  assertEquals(blocked.ok, false);
  assertEquals(blocked.remaining, 0);
  assertEquals(blocked.retryAfterSeconds, 60);
});

Deno.test('sets the expiry only on the first hit of the window', async () => {
  const store = new FakeStore();
  await rateLimit(store, 'rl:trigger-sos:1.2.3.4', 1, 60);
  await rateLimit(store, 'rl:trigger-sos:1.2.3.4', 1, 60);
  assertEquals(store.expires, [['rl:trigger-sos:1.2.3.4', 60]]);
});

Deno.test('an unconfigured store fails open, and the 429 is well formed', async () => {
  const open = await rateLimit(null, 'rl:health:x', 1, 30);
  assertEquals(open.ok, true);
  const response = tooManyRequests({
    ok: false,
    limit: 1,
    remaining: 0,
    retryAfterSeconds: 42,
  });
  assertEquals(response.status, 429);
  assertEquals(response.headers.get('Retry-After'), '42');
  assertEquals(rateLimitKey('validate-pin', '@user/1'), 'rl:validate-pin:@user1');
});
