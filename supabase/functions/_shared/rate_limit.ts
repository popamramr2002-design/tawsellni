// F5 — rate limiting shared by the four public Edge Functions.
//
// Upstash Redis over HTTP: the functions are stateless and a per-instance Map
// would reset on every cold start and differ between instances. The store is an
// interface so the tests (and a deployment without Upstash yet, DEBT-036) can
// run without a network.
//
// Fail-open is deliberate: if Upstash is not configured, the function keeps
// working rather than turning a missing secret into an outage. When it *is*
// configured, `incr` + `expire` on the first hit is the whole algorithm — one
// round trip per call, no read-modify-write race.

export interface RateStore {
  incr(key: string): Promise<number>;
  expire(key: string, seconds: number): Promise<unknown>;
}

export interface RateLimitResult {
  ok: boolean;
  limit: number;
  remaining: number;
  retryAfterSeconds: number;
}

export function rateLimitKey(scope: string, identifier: string): string {
  const safeScope = scope.replace(/[^a-z0-9_:-]/gi, '').slice(0, 40);
  const safeId = identifier.replace(/[^a-zA-Z0-9_@.:+-]/g, '').slice(0, 80);
  return `rl:${safeScope}:${safeId}`;
}

export async function rateLimit(
  store: RateStore | null,
  key: string,
  limit: number,
  windowSeconds: number,
): Promise<RateLimitResult> {
  if (store === null) {
    // Not configured: allow, but mark the result so the caller can log it.
    return { ok: true, limit, remaining: limit, retryAfterSeconds: 0 };
  }
  const current = await store.incr(key);
  if (current === 1) await store.expire(key, windowSeconds);
  const remaining = Math.max(0, limit - current);
  return {
    ok: current <= limit,
    limit,
    remaining,
    retryAfterSeconds: current <= limit ? 0 : windowSeconds,
  };
}

export function tooManyRequests(result: RateLimitResult): Response {
  return new Response(
    JSON.stringify({ error: 'rate_limited', retry_after: result.retryAfterSeconds }),
    {
      status: 429,
      headers: {
        'Content-Type': 'application/json',
        'Retry-After': String(result.retryAfterSeconds),
      },
    },
  );
}

/**
 * Upstash is optional. The dynamic import keeps `deno test` offline: a test that
 * never calls this never resolves the npm package.
 */
export async function createUpstashStore(
  env: (name: string) => string | undefined,
): Promise<RateStore | null> {
  const url = env('UPSTASH_REDIS_URL');
  const token = env('UPSTASH_REDIS_TOKEN');
  if (!url || !token) return null;
  const { Redis } = await import('npm:@upstash/redis@1');
  const redis = new Redis({ url, token });
  return {
    incr: (key: string) => redis.incr(key) as Promise<number>,
    expire: (key: string, seconds: number) => redis.expire(key, seconds),
  };
}
