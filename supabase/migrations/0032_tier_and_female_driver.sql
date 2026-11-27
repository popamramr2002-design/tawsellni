-- Phase A — Step 5: closes DEBT-005 (female-driver preference) and tightens the
-- constraints the earlier steps left for later.
--
-- 1. `users.gender` — the UI may only offer the female-driver switch to women,
--    so the profile needs the fact. Nullable: existing accounts stay unknown and
--    the app then shows the switch with a "for women only" note instead of
--    hiding it silently.
-- 2. `user_safety_settings.female_driver_only` — the rider's preference.
-- 3. Captain-side proof: `is_female_verified` + the verification document. An
--    admin checks the document; the app never reads the file URL for riders.
-- 4. `eligible_captains_for_ride()` — the matching rule in one place, so a
--    client cannot forget the filter.
-- 5. The `service_types.service_id` bridge becomes NOT NULL once the backfill in
--    0031 left no gap (guarded: on an un-backfilled database it stays nullable).
-- 6. The constraints 0023–0031 promised but did not create.

-- ---------- 1. gender ----------
alter table public.users add column if not exists gender text;

do $$ begin
  alter table public.users
    add constraint users_gender_check check (gender is null or gender in ('male', 'female'));
exception when duplicate_object then null; end $$;

-- ---------- 2. rider preference ----------
alter table public.user_safety_settings
  add column if not exists female_driver_only boolean not null default false;

-- ---------- 3. captain verification ----------
alter table public.captain_profiles
  add column if not exists is_female_verified boolean not null default false;
alter table public.captain_profiles
  add column if not exists female_verification_doc_url text;

create index if not exists captain_profiles_female_idx
  on public.captain_profiles (is_female_verified, docs_verified)
  where is_female_verified = true;

-- ---------- 4. matching rule ----------
-- Returns the captain ids a ride may be offered to. Kept SECURITY DEFINER so the
-- rider never needs SELECT on captain_profiles, and STABLE so the planner can
-- inline it inside an offers query.
create or replace function public.eligible_captains_for_ride(
  p_rider_id uuid,
  p_ride_id uuid
) returns table (captain_id uuid)
language plpgsql stable security definer set search_path = public as $$
declare
  v_female_only boolean;
begin
  select female_driver_only into v_female_only
    from user_safety_settings
   where user_id = p_rider_id;

  if coalesce(v_female_only, false) then
    return query
      select cp.user_id
        from captain_profiles cp
       where cp.is_female_verified = true
         and cp.docs_verified = true
         and cp.active = true;
  else
    return query
      select cp.user_id
        from captain_profiles cp
       where cp.docs_verified = true
         and cp.active = true;
  end if;
end $$;

comment on function public.eligible_captains_for_ride(uuid, uuid) is
  'Captain ids a ride may be offered to. p_ride_id is accepted for future per-ride filters (tier, vehicle) and is intentionally unused for now.';

grant execute on function public.eligible_captains_for_ride(uuid, uuid) to authenticated;

-- ---------- 5. final services ↔ service_types link ----------
-- Only promote to NOT NULL when nothing is left unlinked, so the migration is
-- safe on a database whose `scope` values did not match the 0031 backfill.
do $$
begin
  if not exists (select 1 from public.service_types where service_id is null) then
    alter table public.service_types alter column service_id set not null;
  end if;
end $$;

-- ---------- 6. the missing constraints ----------
do $$ begin
  alter table public.user_safety_settings
    add constraint user_safety_settings_contacts_check
    check (jsonb_typeof(emergency_contacts) = 'array'
       and jsonb_array_length(emergency_contacts) <= 3);
exception when duplicate_object then null; end $$;

do $$ begin
  alter table public.requests
    add constraint requests_ride_pin_format_check
    check (ride_pin is null or ride_pin ~ '^[0-9]{4}$');
exception when duplicate_object then null; end $$;

do $$ begin
  alter table public.requests
    add constraint requests_shared_with_limit_check
    check (array_length(shared_with, 1) is null or array_length(shared_with, 1) <= 10);
exception when duplicate_object then null; end $$;

do $$ begin
  alter table public.services
    add constraint services_code_format_check check (code ~ '^[a-z][a-z0-9_]*$');
exception when duplicate_object then null; end $$;

do $$ begin
  alter table public.payment_methods
    add constraint payment_methods_code_format_check check (code ~ '^[a-z][a-z0-9_]*$');
exception when duplicate_object then null; end $$;

do $$ begin
  alter table public.school_invoices
    add constraint school_invoices_discount_check check (discount <= amount);
exception when duplicate_object then null; end $$;

do $$ begin
  alter table public.school_invoices
    add constraint school_invoices_total_check check (total <= amount);
exception when duplicate_object then null; end $$;

-- 0031 added the panel switch; 0023 added the shell switch. Both must stay false
-- by default on a fresh database (the inserts are in those migrations).
