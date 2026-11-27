# ADR-004 — Spatial indexing with PostGIS (not h3)

- **Status:** Accepted (2026-11-26) — closes DEBT-034
- **Migration:** `supabase/migrations/0044_spatial_postgis.sql`
- **Context:** "which online captains are within N metres, nearest first".

## Decision

Use **PostGIS** `geography(Point, 4326)` with a GiST index on
`captain_profiles.current_location`, and one SQL function `nearby_captains`.

## Why not h3

h3 is not available in this Supabase project: it needs an extension that is not
installed, and an app-side library plus a stored cell column, which duplicates
the coordinate and has to be recomputed on every update. PostGIS is available on
the project and answers the exact predicate (`ST_DWithin`) with an index.

## What was measured first

| check | result |
|---|---|
| `pg_available_extensions`: postgis | true |
| `pg_available_extensions`: pg_cron | true |
| `captain_profiles.current_lat / current_lng / is_online` | **absent** → added by 0044 |
| postgis installed after 0044 | true, schema `extensions` |

The plan in the brief assumed the three columns existed. They did not; the
migration adds them (and nothing reads them before).

## Shape

- `current_location` is `GENERATED ALWAYS AS (…) STORED`: it cannot drift from
  lat/lng, and there is no trigger to forget on a bulk update.
- `nearby_captains(lat, lng, radius)` is `STABLE SECURITY DEFINER`, filters
  `is_online and active and docs_verified`, orders by distance and caps at 50.
- `captain_set_location(lat, lng, online)` is the only write path: it updates the
  caller's own row, so no broad UPDATE grant on `captain_profiles` is needed.

## Measured results (project `myptlgscewojxsisulwt`, 2026-11-26)

| check | result |
|---|---|
| functional: captain at Tahrir, query 72 m away | 1 row, `distance = 72.5 m` |
| query 1 km away from another city | 0 rows |
| captain set `is_online = false` | 0 rows |
| spatial-only predicate, `enable_seqscan = off` | `Index Scan using idx_captains_location_gist`, Index Cond `current_location && _st_expand(…)`, execution 0.311 ms |
| full filter at ~1 captain row | planner chooses `captain_active_idx` + GiST filter (0.151 ms) — expected at this row count |

The full plan will prefer the GiST index once the table is populated; the
spatial-only plan proves the index is usable. Row count during the measurement:
1 captain profile.

## Limits / follow-ups

- No distance-based **pricing** uses this yet; it is a matching primitive.
- Real cardinality (hundreds of drivers) is a staging measurement — DEBT-035.
- If PostGIS ever becomes the bottleneck, evaluate an in-app h3 cell store then
  (DEBT-039, low).
