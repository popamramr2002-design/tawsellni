# Realtime — how it works here, and the polling fallback

The app's live screens (ride tracking, shipment tracking, ride chat) read a
Supabase `.stream()` when the remote flag `realtime_enabled` is **on** (the
default) and a 3-second poll when it is **off**. That is the whole design: one
flag, two paths, and the same repository call behind both.

> **Measured 2026-11-26 on `myptlgscewojxsisulwt`** — no client has been run
> against it (no Flutter SDK in the build environment), so everything below is
> database-side proof plus code review. See §5 for the manual test that is still
> owed.

---

## 1. What Realtime is, in one paragraph

Postgres writes every committed change to the WAL. Supabase Realtime tails that
WAL, filters it by what the publication `supabase_realtime` lists, and pushes the
`INSERT` / `UPDATE` / `DELETE` payload to websocket subscribers. Nothing reaches
a client unless **three** things are all true:

1. the table is in the publication (`pg_publication_tables`),
2. the subscribing user passes the table's RLS policy (Realtime re-checks it per
   subscriber, not per publication),
3. the payload carries the columns the client filters on (this is what REPLICA
   IDENTITY controls — §2).

A failure in any one of them is silent by design: the channel stays open and
simply never emits.

---

## 2. `REPLICA IDENTITY`: DEFAULT vs FULL

`ALTER TABLE … REPLICA IDENTITY` decides what Postgres writes into the WAL as the
*old* row.

| | `DEFAULT` (`relreplident = 'd'`) | `FULL` (`relreplident = 'f'`) |
|---|---|---|
| old row in WAL | primary key only | every column |
| `old_record` in the payload | `{id: …}` or empty | the whole previous row |
| filter on a non-key column (`rider_id`) matches an `UPDATE`/`DELETE` | **no** | yes |
| WAL volume | small | larger (the full row, twice) |
| use when | append-only tables | rows that change status in place |

Rules of thumb applied in migration `0041_realtime_identity.sql`:

- **FULL** — `requests` (searching → accepted → started → completed / cancelled),
  `shipments`, `grocery_orders`, `emergency_alerts` (acknowledged). All four are
  read with `.eq('rider_id', …)` / `.eq('customer_id', …)`, so a filter must
  match a row whose key is not the filtered column.
- **DEFAULT, on purpose** — `trips`, `shipment_checkpoints`, `messages`,
  `notifications`. They are appended, never edited in place; FULL would only cost
  WAL and memory.

`replica identity` has no `IF NOT EXISTS`, so the migration guards on
`pg_class.relreplident <> 'f'` inside a `do $$` loop and is safe to re-run
(verified: a second execution is a no-op).

---

## 3. RLS and Realtime

Realtime runs the subscriber's JWT through the same policies as a REST call.
Consequences worth knowing:

- a rider subscribed to `requests` sees only rows their `select` policy allows —
  their own requests, plus the captain's when a policy grants it;
- `messages` is scoped by ride membership; an outsider's channel receives nothing
  even though the table is published;
- an RLS denial looks exactly like "no events": no error frame, no warning. If a
  screen is frozen, check the policy before the publication;
- `service_role` bypasses RLS, which is why the Edge Functions can write rows no
  client could.

---

## 4. Why the polling fallback exists

Realtime is the primary path, but four real situations leave a `.stream()` empty:

| situation | symptom | covered by |
|---|---|---|
| table not in the publication (a deployment at migration ≤ 0040) | initial snapshot, then nothing | poll |
| channel errors (auth expiry, socket dropped, RLS changed mid-session) | error frame, stream ends | poll (`withPollFallback`) |
| the admin set `realtime_enabled = false` | — | poll |
| device/proxy blocks websockets | stream opens, never delivers | `realtime_enabled = false` (manual) |

`lib/core/realtime/poll_fallback.dart` implements the middle case: the realtime
stream is passed through, and **only if it errors** does the generator continue
with the polling stream. A channel that is merely quiet is *not* treated as
broken — otherwise every idle screen would poll for nothing.

The 3-second interval is the one the spec asks for; it is a constant in each
`_poll*` helper, not a setting. `CaptainDashboardScreen` keeps its own 15-second
`Timer.periodic` (deliberate — a captain list does not need 3-second latency, and
every tick is a query per captain; DEBT-022).

### Where each screen stands

| screen | provider | stream | 3s poll | switch |
|---|---|---|---|---|
| ride tracking / rating | `rideLiveProvider` | ✅ `requests` | ✅ | `realtime_enabled` + error fallback |
| ride chat | `rideMessagesProvider` | ✅ `messages` | ✅ | same |
| shipment tracking | `shipmentLiveProvider` | ✅ `shipments` | ✅ | same (DEBT-013) |
| ship home shortcut | `currentShipmentProvider` | ✅ `shipments` | ✅ | same |
| captain incoming requests | `nearbyRequestsProvider` | ❌ none | ✅ 15s | timer only (DEBT-022) |
| grocery order | — | ❌ no live screen | — | checkout shows `lastOrderId`, nothing tracks it yet |
| safety settings | `SupabaseSafetyRepository` | ✅ `user_safety_settings` | ❌ | value re-read on screen open |

### Verified: 8/8 published, identity set

Query and result (2026-11-26):

```sql
select c.relname as tablename,
       c.relreplident as replica_identity,
       (select count(*) from pg_publication_tables p
         where p.pubname = 'supabase_realtime'
           and p.schemaname = 'public' and p.tablename = c.relname) as in_publication
  from pg_class c
  join pg_namespace n on n.oid = c.relnamespace and n.nspname = 'public'
 where c.relkind = 'r'
   and c.relname in ('requests','trips','shipments','shipment_checkpoints',
                     'messages','notifications','grocery_orders','emergency_alerts')
 order by c.relname;
```

| tablename | in publication | replica identity |
|---|---|---|
| `emergency_alerts` | ✅ | `f` (FULL) |
| `grocery_orders` | ✅ | `f` (FULL) |
| `messages` | ✅ | `d` (DEFAULT) |
| `notifications` | ✅ | `d` (DEFAULT) |
| `requests` | ✅ | `f` (FULL) |
| `shipment_checkpoints` | ✅ | `d` (DEFAULT) |
| `shipments` | ✅ | `f` (FULL) |
| `trips` | ✅ | `d` (DEFAULT) |

8/8 published, 4/4 mutable tables FULL. `schema_migrations` holds 41 rows
(`0041` recorded).

---

## 5. Testing Realtime by hand

Needs a signed-in client (phone/simulator) — the Dashboard cannot subscribe.

1. **Turn the flag on** (it is the default, but a project may have drifted):

   ```sql
   select key, value from public.app_settings where key = 'realtime_enabled';
   -- { "enabled": true }  or  absent  → realtime path
   ```

2. **Open the screen** — rider: `/ride/tracking/<ride_id>` (flag
   `ride_tracking_enabled` must be on); shipment: `/ship/tracking/<shipment_id>`.

3. **Write from SQL**, as the same rider (`rider_id` = the signed-in uuid so RLS
   lets the change through):

   ```sql
   -- a status change on an existing row: proves FULL identity works
   update public.requests set status = 'accepted' where id = '<ride_id>';

   -- a new chat line: proves INSERT delivery
   insert into public.messages (order_id, sender_id, body)
   values ('<ride_id>', auth.uid(), 'اختبار realtime');
   ```

4. **Expect** the timeline/bubble to change within ~1 s with no reload.

5. **Prove RLS still applies:** run the same insert as a different user, or open
   the channel with a second account — the event must not arrive.

6. **Prove the fallback:** set `realtime_enabled = false`
   (`supabase/enable_feature_flags.sql` shape), restart the app, repeat step 3 —
   the screen must update within ~3 s.

Dashboard → **Database → Publications** shows the same publication list as §4 if
you prefer a UI to the query.

---

## 6. Common failures, and what each one is

| symptom | cause | fix |
|---|---|---|
| "no rows" / channel subscribes, payload is empty | RLS: the subscriber's policy does not cover that row | read the policy for the table (`pg_policies`); the `select` policy is the one Realtime applies |
| an `UPDATE` never arrives, `INSERT` works | `REPLICA IDENTITY` is DEFAULT and the client filters on a non-key column | `alter table … replica identity full` (migration 0041) |
| the payload arrives twice | the table was added to the publication twice, or two clients each subscribed to the same channel name | dedupe by row `id`; check `pg_publication_tables` |
| "not receiving" anything at all, no error | the table is **not** in `supabase_realtime` | `alter publication supabase_realtime add table public.<t>` — guarded, as in 0040 |
| works on one device, not another | websockets blocked (proxy/VPN) | `realtime_enabled = false` → poll path |
| the first value shows, then nothing, and the log says `error` | channel errored after opening | automatic: `withPollFallback` switches to the poll |
| table changes do not reach the client after a migration | the migration recreated the table (drop/create), which drops it from the publication | re-add it; migrations here never drop a published table for this reason |

Logs: app side `flutter logs` (filter `Realtime`); server side Dashboard →
**Logs → Realtime**, and **Realtime → Reports** for connected clients, messages
and WAL throughput.
