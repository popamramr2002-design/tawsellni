// One-line rate limiting for the public functions (F5).
//
// The policies are fixed here so a function cannot silently change its budget:
// validate-pin 3/min, trigger-sos 1/min, share-ride 10/hour, request-otp 1/45s.
// Keyed by client IP — the caller is unauthenticated at the point these run, so
// there is no user id yet. `fraud-check` keeps its own 30/min budget inline
// because it rate limits before parsing its body; `health` is not limited.

import { createUpstashStore, rateLimit, tooManyRequests } from './rate_limit.ts';

export interface RatePolicy {
  scope: string;
  limit: number;
  windowSeconds: number;
}

export const RATE_POLICIES: Record<string, RatePolicy> = {
  'validate-pin': { scope: 'validate-pin', limit: 3, windowSeconds: 60 },
  'trigger-sos': { scope: 'trigger-sos', limit: 1, windowSeconds: 60 },
  'share-ride': { scope: 'share-ride', limit: 10, windowSeconds: 3600 },
  'request-otp': { scope: 'request-otp', limit: 1, windowSeconds: 45 },
};

export function clientIp(req: Request): string {
  const forwarded = req.headers.get('x-forwarded-for');
  if (forwarded) return forwarded.split(',')[0].trim();
  return req.headers.get('cf-connecting-ip') ?? 'unknown';
}

/** Null when the request may proceed; a 429 Response when it may not. */
export async function guard(
  req: Request,
  policy: RatePolicy,
  env: (name: string) => string | undefined = (name) => Deno.env.get(name),
): Promise<Response | null> {
  const store = await createUpstashStore(env);
  const result = await rateLimit(
    store,
    `rl:${policy.scope}:${clientIp(req)}`,
    policy.limit,
    policy.windowSeconds,
  );
  return result.ok ? null : tooManyRequests(result);
}
