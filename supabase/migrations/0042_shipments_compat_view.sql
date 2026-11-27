-- 0042_shipments_compat_view.sql
--
-- Why this exists
-- ---------------
-- The domain word for the person who books a shipment is «المرسل» (sender), and
-- more than one document, ticket and test fixture has reached for
-- `shipments.sender_id`. The column is actually `rider_id` (0033), so those
-- queries failed with 42703 "column sender_id does not exist" (DEBT-032).
--
-- Renaming the column was rejected: `shipments` is already read by the Flutter
-- repository, the admin pages, the realtime publication and two indexes, and a
-- rename is a breaking change for all of them plus every stored query. This
-- migration adds the second name as a read-only surface instead, and leaves
-- `shipments` untouched.
--
-- security_invoker = true is not optional
-- ---------------------------------------
-- A view without it runs with the privileges of its *owner* (postgres), and the
-- owner bypasses RLS. Granting SELECT on such a view to `authenticated` would
-- hand every user every shipment row. `security_invoker = true` makes the view
-- execute as the caller, so the existing policies on `public.shipments`
-- ("shipments rider read": rider_id = auth.uid() or carrier_id = auth.uid() or
-- is_admin()) still decide what comes back. Keep it if this view is ever
-- redefined.
--
-- `select *` is expanded when the view is created, so a column added to
-- `shipments` later does NOT appear here until this view is redefined. That is
-- deliberate: the compatibility surface should stay at the shape callers rely on.
--
-- Idempotent: `create or replace` on an existing view keeps its grants, the
-- revoke/grant pair is safe to re-run, and no data is touched.

create or replace view public.shipments_v
  with (security_invoker = true)
as
  select *, rider_id as sender_id from public.shipments;

comment on view public.shipments_v is
  'Read-only compatibility surface over public.shipments. `sender_id` is an alias of `rider_id` (DEBT-032). Runs with security_invoker, so the RLS policies on public.shipments apply to the caller — never redefine it without security_invoker = true.';

-- Signed-in clients may read it (subject to RLS). No anonymous grant: nothing in
-- the app reads shipments without a session, and an anon read surface over
-- delivery addresses and phone numbers is exactly what this hardening pass should
-- not add. An anon caller is refused by the missing grant, not by RLS.
--
-- The `revoke all ... from authenticated` is load-bearing. Supabase's default
-- privileges grant ALL on every new object in `public` to `authenticated`, and a
-- single-table view is auto-updatable in Postgres, so without this revoke the
-- "read-only" surface would also accept INSERT/UPDATE/DELETE through the view
-- (measured 2026-11-26: authenticated held INSERT, UPDATE, DELETE, TRUNCATE on
-- shipments_v right after creation). Writes must stay on `public.shipments`,
-- where the insert/update policies are written and tested.
revoke all on public.shipments_v from anon;
revoke all on public.shipments_v from authenticated;
grant select on public.shipments_v to authenticated;

-- No insert/update/delete grant, and a view over a single table is not
-- auto-updatable through `create or replace` here in a way we want to rely on:
-- writes keep going to `public.shipments`, where the insert/update policies live.
