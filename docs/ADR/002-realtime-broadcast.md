# ADR-002 — WebSocket broadcast for captain positions

- **Status:** Accepted (2026-11-26)
- **Context:** the captain app reports a position every 3–5 seconds; the rider
  map must follow it.
- **Code:** `lib/core/realtime/location_broadcast.dart`

## Decision

Use Supabase Realtime **broadcast** (`ride:<request_id>`, event `location`) for
positions. Keep `postgres_changes` for the durable, low-frequency ride events
(accepted, started, arrived, completed, cancelled, PIN).

## Why

`postgres_changes` on `trip_locations` would make every tick a replication event:
Postgres decodes it, evaluates RLS on the replica and fans it out to every
subscriber. `trip_locations` is one row per trip updated in place, so the stream
mostly re-sends the same row and the cost scales with captains × subscribers.

Broadcast is fire-and-forget, never touches a table, and is already authorised by
the channel subscription. The DB write (`pushLocation`) still happens, so the
position survives a dropped socket and a late joiner can read the last row.

## Shape

```
captain:  LocationBroadcast.startBroadcasting(rideId, positions)
          positions.add({'lat', 'lng'}) every tick
          → throttle (3 s) → sendBroadcastMessage('ride:<id>', 'location')

rider:    subscribeToLocation(rideId)
          → LocationBroadcastPayload.tryParse (range-checked)
          → RideMap(captain.copyWith(lat, lng))
          → channel removed on cancel (autoDispose)
```

Guarantees:

- `send` never throws; a dead channel leaves the DB path working.
- A malformed payload is dropped (`tryParse` rejects NaN, out-of-range and
  non-numeric coordinates), so the car cannot be placed in the ocean.
- The channel is removed on dispose/cancel; no widget owns a channel after it
  closes.
- `realtime_enabled` and `withPollFallback` are untouched: when the flag is off
  the app keeps its existing polling path.

## Tests

`test/location_broadcast_test.dart`: payload round-trip, invalid payload
rejection, throttle window. What is **not** unit-tested: a real socket round trip
(no staging in Part F; E2E is Part G).

## Consequences

- Positions are ephemeral: a rider who opens the screen mid-trip sees the map
  once the captain's next tick arrives, or the last `trip_locations` row if the
  repository has already loaded it.
- Broadcast has no server-side history or replay; nothing else should rely on it
  for durable state.
