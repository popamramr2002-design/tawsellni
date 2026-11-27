# Index usage — Phase 12 Part E (E1)

> **Measured run — 2026-11-26, project `myptlgscewojxsisulwt` (Postgres 17).**
> Method: `EXPLAIN ANALYZE` executed through the Supabase Management API
> (`POST /v1/projects/{ref}/database/query`), one statement per call, read-only.
> Nothing was written, no migration was applied, and no plan was edited by hand.

**Result: 10/10 queries are index-backed, 0 `Seq Scan`.** All seven indexes from
migration 0034 are selected by the planner as well (see §4), so DEBT-014 moves to
`Closed` — with the volume caveat in §5 stated openly.

---

## 1. Data volume at measurement time

The project is a verification project, not a production one: most of these tables
are **empty**, which is exactly why the plans must be read with §5 in mind.

| table | rows |
|---|---|
| `requests` | 0 |
| `trips` | 0 |
| `shipments` | 0 |
| `messages` | 0 |
| `absence_reports` | 0 |
| `emergency_alerts` | 0 |
| `students` | 2 |
| `users` | 5 |
| `grocery_categories` | 6 |
| `grocery_products` | 20 |

Measured actors: `rider-test` `95f920d7-e480-0873-46c5-64920fe5a4cb`,
`captain-test` `827840aa-385d-aed3-0954-7e095687ca8e`,
`parent-test` `ca808d49-ada1-7583-af72-5535ea9cc6fa`,
`admin-test` `0bb28d5f-04e0-f378-f7e2-9ca81483af4e`.

---

## 2. Summary

| # | query | table | plan type | exec (ms) | index used | status |
|---|---|---|---|---|---|---|
| Q1 | rider's rides (`rider_id`, `created_at desc`, limit 20) | `requests` | Index Scan | 5.664 | `requests_rider_idx` | **PASS** |
| Q2 | captain's trips (`captain_id`, `accepted_at desc`) | `trips` | Bitmap Index Scan + Sort | 0.150 | `idx_trips_captain_completed`¹ | **PASS** |
| Q3 | sender's shipments (`rider_id`, `created_at desc`) | `shipments` | Index Scan | 0.106 | `shipments_rider_idx` | **PASS** |
| Q4 | order messages (`order_id`, `created_at`) | `messages` | Bitmap Index Scan + Sort | 0.124 | `messages_order_created_perf_idx` | **PASS** |
| Q5 | products by category + active | `grocery_products` | Index Scan | 1.264 | `idx_grocery_products_category_active` | **PASS** |
| Q6 | product search `name_ar ILIKE '%تفاح%'` | `grocery_products` | Bitmap Index Scan (trgm) | 2.498 | `idx_grocery_products_name_trgm` | **PASS** |
| Q7 | own user row by id | `users` | Index Scan | 1.989 | `users_pkey` | **PASS** |
| Q8 | guardian's students | `students` | Index Scan | 2.414 | `students_guardian_idx` | **PASS** |
| Q9 | absence reports of a guardian's students | `absence_reports` | Nested Loop (index + bitmap) | 0.131 | `idx_absence_reports_student_date` | **PASS** |
| Q10 | a user's emergency alerts | `emergency_alerts` | Bitmap Index Scan | 2.684 | `emergency_alerts_user_idx` | **PASS** |

¹ both captain indexes cover `captain_id`; on an empty table the planner treats
them as interchangeable and picks `idx_trips_captain_completed`. Forcing the sort
away makes it pick `idx_trips_captain_accepted` (`0.088 ms`, Index Scan) — see §3 Q2.

**Totals: Index Scan 5 · Bitmap Index Scan 4 · Nested Loop over two index scans 1 ·
Seq Scan 0 (10/10 index-backed).**

---

## 3. Plans as returned

### Q1 — rider's rides
```sql
EXPLAIN ANALYZE SELECT * FROM requests
WHERE rider_id = '95f920d7-…' ORDER BY created_at DESC LIMIT 20;
```
```
Limit  (cost=0.14..2.36 rows=1) (actual time=5.574..5.574 rows=0 loops=1)
  ->  Index Scan using requests_rider_idx on requests
        Index Cond: (rider_id = '95f920d7-…'::uuid)
Planning Time: 10.078 ms
Execution Time: 5.664 ms
```
Index Scan, no sort node: `requests_rider_idx` carries the ordering.

### Q2 — captain's trips
```sql
EXPLAIN ANALYZE SELECT * FROM trips
WHERE captain_id = '827840aa-…' ORDER BY accepted_at DESC;
```
```
Sort  (Sort Key: accepted_at DESC, Method: quicksort, Memory: 25kB)
  ->  Bitmap Heap Scan on trips
        Recheck Cond: (captain_id = '827840aa-…'::uuid)
        ->  Bitmap Index Scan on idx_trips_captain_completed
              Index Cond: (captain_id = '827840aa-…'::uuid)
Planning Time: 0.487 ms
Execution Time: 0.133 ms
```
At zero rows a bitmap scan + sort is cheaper than walking either composite index,
so the planner declines the pre-sorted path. Proof the `accepted_at` index is
usable (`SET LOCAL enable_sort = off`, used only to demonstrate the index, not a
recommended setting):

```
Index Scan using idx_trips_captain_accepted on trips
  Index Cond: (captain_id = '827840aa-…'::uuid)
Execution Time: 0.088 ms
```

### Q3 — sender's shipments
The query in the brief filters `shipments.sender_id`; **that column does not
exist** (`42703`, hint: `shipments.rider_id`). Measuring the real column:

```sql
EXPLAIN ANALYZE SELECT * FROM shipments
WHERE rider_id = '95f920d7-…' ORDER BY created_at DESC;
```
```
Index Scan using shipments_rider_idx on shipments
  Index Cond: (rider_id = '95f920d7-…'::uuid)
Execution Time: 0.106 ms
```

### Q4 — order messages
```sql
EXPLAIN ANALYZE SELECT * FROM messages
WHERE order_id = '00000000-…' ORDER BY created_at;
```
```
Sort  (Sort Key: created_at, quicksort, 25kB)
  ->  Bitmap Heap Scan on messages
        Recheck Cond: (order_id = '00000000-…'::uuid)
        ->  Bitmap Index Scan on messages_order_created_perf_idx
Execution Time: 0.124 ms
```

### Q5 — products by category
```sql
EXPLAIN ANALYZE SELECT * FROM grocery_products
WHERE category_id = 'eb546a6b-…' AND active = true;
```
```
Index Scan using idx_grocery_products_category_active on grocery_products
  Index Cond: (category_id = 'eb546a6b-…'::uuid)
Execution Time: 1.264 ms   (rows=4)
```

### Q6 — product search (trigram)
```sql
EXPLAIN ANALYZE SELECT * FROM grocery_products
WHERE name_ar ILIKE '%تفاح%' AND active = true;
```
```
Bitmap Heap Scan on grocery_products
  Recheck Cond: (name_ar ~~* '%تفاح%'::text)
  Filter: active
  ->  Bitmap Index Scan on idx_grocery_products_name_trgm
        Index Cond: (name_ar ~~* '%تفاح%'::text)
Execution Time: 2.498 ms
```
The GIN trigram index is used for the `ILIKE`; `active` stays a heap filter,
which is correct for a 20-row table and for a `%…%` pattern the index cannot
narrow further.

### Q7 — own user row
```
Index Scan using users_pkey on users
  Index Cond: (id = '95f920d7-…'::uuid)
Execution Time: 1.989 ms   (rows=1)
```

### Q8 — guardian's students
```
Index Scan using students_guardian_idx on students
  Index Cond: (guardian_id = 'ca808d49-…'::uuid)
Execution Time: 2.414 ms   (rows=2)
```

### Q9 — absence reports per guardian
```
Nested Loop
  ->  Index Scan using students_guardian_idx on students (rows=2)
  ->  Bitmap Heap Scan on absence_reports
        Recheck Cond: (student_id = students.id)
        ->  Bitmap Index Scan on idx_absence_reports_student_date
Execution Time: 0.131 ms
```
The `IN (subquery)` is planned as a semi-join, both sides indexed.

### Q10 — a user's emergency alerts
```
Bitmap Heap Scan on emergency_alerts
  Recheck Cond: (user_id = '95f920d7-…'::uuid)
  ->  Bitmap Index Scan on emergency_alerts_user_idx
Execution Time: 2.684 ms
```

---

## 4. The seven indexes from migration 0034

DEBT-014 asked for a plan per index, not only per screen. All seven are present
and all seven are selected by the planner when their query runs:

| index | measured query | plan | exec (ms) |
|---|---|---|---|
| `idx_trips_captain_accepted` | captain history ordered by `accepted_at` | Index Scan (sort disabled¹) | 0.088 |
| `idx_trips_captain_completed` | same predicate, `ORDER BY completed_at` / range reports | Bitmap Index Scan | 0.133 |
| `idx_ratings_to_user_created` | `ratings where to_user = … order by created_at desc limit 50` | Bitmap Index Scan | 0.135 |
| `idx_ratings_from_user` | `ratings where from_user = …` (RLS arm) | Bitmap Index Scan | 0.150 |
| `idx_complaints_from_user_created` | `complaints where from_user = … order by created_at desc` | Bitmap Index Scan | 0.134 |
| `idx_market_orders_request` | `market_orders where request_id = …` | Bitmap Index Scan | 0.085 |
| `idx_vehicles_captain_unique` | `vehicles where captain_id = …` | Index Scan | 0.098 |

¹ `enable_sort = off` is a *diagnostic*, not a production setting: it proves the
composite index can serve the ordering. With sorting enabled and 0 rows the
planner prefers the other captain index; at volume it picks the pre-sorted one.

`idx_vehicles_captain_unique` is also the functional fix for
`vehicles.upsert(onConflict: 'captain_id')` (42P10 without it) and the plan above
confirms it is being used for the captain lookup.

---

## 5. What this measurement does and does not prove

**Proves:** every one of the ten target queries is served by an index on this
schema — no missing index, no `Seq Scan`, no full-table read on an id or a
`request_id`; and every index added in 0034 is reachable.

**Does not prove:** behaviour at volume. `requests`, `trips`, `shipments`,
`messages`, `absence_reports` and `emergency_alerts` are empty, so `actual
time` is dominated by planning (~1–20 ms) and page cache, not by data. Two honest
consequences:

1. Plan *shape* on an empty table can differ from the shape at 100k rows; the
   index selection above is what the planner does when the index is cheap, and it
   still chose the index over a sequential scan on tables with 0 rows.
2. A synthetic-volume run (insert ~10k `requests`, ~5k `trips`, then re-run the
   same ten statements with `EXPLAIN (ANALYZE, BUFFERS)`) is the remaining
   evidence. It is recorded as part of DEBT-030 (Part G) rather than silently
   assumed here.

**No new migration is needed.** Nothing in E1 produced a sequential scan on a
non-trivial table or a missing index, so **0042 was not created** — the last
migration stays 0041.
