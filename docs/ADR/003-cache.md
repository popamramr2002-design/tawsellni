# ADR-003 — In-process LRU + TTL cache

- **Status:** Accepted (2026-11-26)
- **Code:** `lib/core/cache/app_cache.dart`
- **Context:** catalogue reads (areas, pricing rules, grocery aisles, vehicles)
  change rarely, but every booking screen fetched them again.

## Decision

Cache those reads in a bounded, per-process LRU with an explicit TTL. No new
dependency: a ~90-line `MemoryCache<K, V>` (LinkedHashMap + expiry) covers the
need, and a package would still have to be verified on this Flutter version.

| Cache | Entries | TTL | Wired into |
|---|---|---|---|
| `governorates` | 10 | 24 h | `SupabaseRideRepository.governorates` |
| `neighborhoods` | 100 | 24 h | `SupabaseRideRepository.neighborhoods` |
| `pricingRules` | 1 | 5 min | `PricingRepository.loadRules` |
| `vehicles` | 10 | 1 h | reserved (no read path yet) |
| `groceryProducts` | 50 | 10 min | `SupabaseGroceryRepository` categories + products |

## Rules

- Every entry has a TTL; nothing is cached forever.
- `maxEntries` bounds memory and evicts least-recently-used.
- Concurrent `getOrLoad`s for the same key share one in-flight request
  (single-flight), so three rebuilds make one network call.
- `null` is not cached; a missing row is retried next time.
- `AppCache.invalidateAll()` is the single invalidation point for admin edits and
  the settings screen.
- Pricing keeps its existing failure semantics: a failed read falls back to
  `PricingRules.defaults`, never blocks a booking.

## Tests

`test/app_cache_test.dart`: second call served without a load, concurrent loads
deduplicated, TTL expiry, LRU eviction, invalidation. Timings are not asserted
(no wall-clock thresholds on shared CI); the load counter is the proof.

## Consequences / limits

Per-process only: two devices do not share a cache, and a cold start pays the
first request. It is a latency and quota optimisation, not a consistency layer —
writes still go straight to the database.
