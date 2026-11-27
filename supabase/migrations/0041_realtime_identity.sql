-- Phase 12 — Part C: realtime identity for the four mutable tables.
--
-- `pg_class.relreplident` was `d` (DEFAULT) on all eight published tables, which
-- means the WAL record of an UPDATE/DELETE carries only the primary key: a
-- subscriber filtering on a non-key column (`rider_id`, `customer_id`,
-- `user_id`) never matches the *old* row, and `old_record` on the payload is
-- empty. `requests`, `shipments`, `grocery_orders` and `emergency_alerts` are
-- updated in place (status transitions, cancellations, acknowledgements), so
-- they need FULL. `trips`, `shipment_checkpoints`, `messages` and
-- `notifications` are append-only and keep DEFAULT on purpose: FULL writes the
-- whole old row into the WAL for every change.
--
-- Additive and idempotent: `replica identity` cannot use `if not exists`, so the
-- guard is the `relreplident <> 'f'` test in the loop. Requires table ownership
-- (the migration role owns every `public` table here).

do $$
declare
  v_table text;
begin
  foreach v_table in array array[
    'requests', 'shipments', 'grocery_orders', 'emergency_alerts'
  ] loop
    if exists (
      select 1
        from pg_class c
        join pg_namespace n on n.oid = c.relnamespace
       where n.nspname = 'public'
         and c.relname = v_table
         and c.relkind = 'r'
         and c.relreplident <> 'f'
    ) then
      execute format('alter table public.%I replica identity full', v_table);
    end if;
  end loop;
end $$;
