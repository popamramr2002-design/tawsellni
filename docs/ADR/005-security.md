# ADR-005 — Rate limiting for public endpoints

- **Status:** Accepted (2026-11-26); Upstash account is a user action (DEBT-036)
- **Code:** `supabase/functions/_shared/rate_limit.ts`, `_shared/rate_guard.ts`

## Decision

Every unauthenticated public Edge Function is rate-limited per client IP through
Upstash Redis, before any business logic or database read:

| function | limit | window |
|---|---|---|
| `validate-pin` | 3 | 60 s |
| `trigger-sos` | 1 | 60 s |
| `share-ride` | 10 | 3,600 s |
| `request-otp` | 1 | 45 s |
| `fraud-check` | 30 | 60 s |

The per-phone OTP throttle that already existed stays; this adds a second,
IP-scoped rule that a rotating-phone attack cannot bypass.

## Why Upstash

The functions are stateless and horizontally scaled. A per-instance `Map` resets
on every cold start and gives each instance its own counter, so the effective
limit is `limit × instances`. Upstash over HTTP is one round trip (`INCR`, plus
`EXPIRE` only on the first hit) and needs no VPC.

## Failure behaviour

If `UPSTASH_REDIS_URL` / `UPSTASH_REDIS_TOKEN` are unset, `createUpstashStore`
returns null and the limiter **fails open**: the function keeps working. That is
deliberate while the account does not exist (DEBT-036). It is also the one
behaviour to revisit before launch — a production deployment should fail closed
for `request-otp` and `validate-pin` if the store is missing.

## Setup (user action)

1. Create an Upstash Redis database (global, TLS).
2. Add the REST URL and token as Edge Function secrets:
   `supabase secrets set UPSTASH_REDIS_URL=… UPSTASH_REDIS_TOKEN=…`.
3. Deploy the five functions.
4. Confirm a 4th `validate-pin` call within a minute returns `429` with
   `Retry-After: 60`.

## Tests

`supabase/functions/_shared/rate_limit_test.ts` (Deno): allows N, blocks N+1,
sets `EXPIRE` once, fails open with no store, 429 shape and key sanitisation.
The guard itself is a three-line composition of the tested parts.
