-- Phase A — Step 4: the technical debt the earlier steps deferred.
--
-- 1. is_parent(): a guardian check that does NOT touch the user_role enum.
--    Adding 'parent' to the enum would rewrite every policy in 22 migrations
--    that compares `role = 'rider'`, so the relationship (a row in `students`)
--    is the source of truth instead.
-- 2. PIN attempt counters for the validate-pin Edge Function. The brute-force
--    guard lives in the database so a crashed function cannot reset it.
-- 3. The bridging FK from the pricing table (service_types) to the new
--    dynamic catalogue (services). Nullable, so nothing breaks before the
--    backfill and service_types stays the pricing source until Phase I.
-- 4. The `safety_panel_enabled` switch, default false, exactly like
--    `use_new_shells`.

-- ---------- 1. guardian helper ----------
create or replace function public.is_parent() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.students where guardian_id = auth.uid()
  );
$$;

comment on function public.is_parent() is
  'True when the signed-in user is the guardian of at least one student.';

grant execute on function public.is_parent() to authenticated;

-- ---------- 2. PIN attempts ----------
alter table public.requests
  add column if not exists ride_pin_attempts int not null default 0;
alter table public.requests
  add column if not exists ride_pin_locked_until timestamptz;

do $$ begin
  alter table public.requests
    add constraint requests_ride_pin_attempts_check
    check (ride_pin_attempts between 0 and 10);
exception when duplicate_object then null; end $$;

-- Guarded like 0025: the platform may grow a dedicated `rides` table later.
do $$
begin
  if to_regclass('public.rides') is not null then
    alter table public.rides
      add column if not exists ride_pin_attempts int not null default 0;
    alter table public.rides
      add column if not exists ride_pin_locked_until timestamptz;
  end if;
end $$;

-- ---------- 3. services ↔ service_types bridge ----------
alter table public.service_types
  add column if not exists service_id uuid references public.services (id) on delete set null;

create index if not exists service_types_service_idx
  on public.service_types (service_id);

-- Backfill by `scope` (the values seeded in 0004): the ride family, the
-- freight/parcel family and the market family each point at their new service.
update public.service_types st
   set service_id = s.id
  from public.services s
 where st.service_id is null
   and (
     (s.code = 'ride' and st.scope in ('inside_city', 'intercity', 'scooter', 'premium', 'sedan'))
     or (s.code = 'ship' and st.scope in ('freight', 'parcel'))
     or (s.code = 'grocery' and st.scope = 'market')
   );

comment on column public.service_types.service_id is
  'Bridge to the dynamic services catalogue (0026). service_types remains the pricing source until Phase I — see tech_debt.md DEBT-002.';

-- ---------- 4. safety panel switch ----------
insert into public.app_settings (key, value)
values ('safety_panel_enabled', 'false'::jsonb)
on conflict (key) do nothing;
