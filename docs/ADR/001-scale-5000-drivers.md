# ADR-001 — 5,000 concurrent drivers

- **Status:** Accepted (2026-11-26)
- **Context:** Phase 12 Part F, scale target of 5,000 captains online at once.
- **Owners:** platform (user action), app (this repository)

## Decision

Run on **Supabase Pro** with a **Compute Add-on (8 vCPU / 32 GB)** before the
first 5,000-driver city launch. Raise the Realtime connection budget explicitly
and keep one channel per screen.

## Why

The connection ceiling, not CPU, is the first wall:

| Plan | Direct/PostgREST connections | Realtime concurrent |
|---|---|---|
| Free | ~60 | 200 |
| Pro (default) | ~500 | 500 |
| Pro + 8 vCPU / 32 GB | ~10,000 (pooler) | configurable per tenant |

5,000 captains each holding one websocket plus riders browsing the same tables
does not fit the default Pro Realtime budget. The add-on raises both the
Postgres connection ceiling (through the pooler) and the instance's memory for
the Realtime tenant. Numbers are the published Supabase plan limits, not
measurements of this project.

## Checklist (user action, not code)

- [ ] Upgrade the project to **Pro**.
- [ ] Add the **8 vCPU / 32 GB** compute add-on.
- [ ] In Realtime settings, raise the concurrent-connections limit and confirm
      the tenant's `max_concurrent_users`.
- [ ] Point the app at the **pooler** (transaction mode, port 6543) — see
      ADR-006.
- [ ] Re-run the load test in `docs/LOAD_TESTING.md` on staging.

## Monitoring

- Logs: `too_many_connections`, `remaining connection slots are reserved`,
  Realtime `tenant_events` with `presence`/`join` spikes.
- Alerts: connection utilisation > 70% for 5 minutes; Realtime rejects > 1/min.
- App side: channel failures are swallowed by `LocationBroadcast` on purpose
  (the DB path continues); add a warning log there once realtime is exercised on
  staging (Part G).

## Code check performed

`grep -rn "\.channel(" lib/` returned **0** channels before this part. Part F
adds exactly two: one outbound broadcast per active captain trip
(`LocationBroadcast.startBroadcasting`) and one inbound subscription per rider
tracking screen (`subscribeToLocation`, removed on cancel). No screen opens a
channel per widget build, and `postgres_changes` remains only for low-frequency
ride events.
