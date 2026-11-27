-- ═══════════════════════════════════════════════════════════════════════════
-- 0037_captain_screens.sql — Step 10: the captain screens' missing pieces
-- ═══════════════════════════════════════════════════════════════════════════
-- Step 10 was read-then-build: `active_trip_screen`, `captain_home_screen`,
-- `withdraw_screen`, `captain_repository` (14 methods), `documents` and
-- `vehicles` already existed. Reading them first showed exactly two gaps:
--
--   1. `vehicles` has no place for the three photos the vehicle screen shows
--      (front, back, plate). The table was created in 0008 before that screen.
--   2. The PIN gate had columns (`requests.ride_pin`, `ride_pin_attempts`,
--      `ride_pin_locked_until`, 0025 + 0031 + 0032) but no function to verify
--      them: the only implementation lives in the `validate-pin` Edge Function,
--      which is not deployed (DEBT-023). A `security definer` RPC removes the
--      deployment dependency and keeps the attempt/lockout counters server-side
--      where they cannot be reset by the client.
--
-- Nothing else was missing: the stats screen aggregates over `trips`,
-- `offers` and `ratings`, all of which already exist.
--
-- Idempotent: `add column if not exists`, `create or replace function`.
-- ═══════════════════════════════════════════════════════════════════════════

-- ── 1. vehicle photos ──────────────────────────────────────────────────────
-- Storage paths inside the private `documents` bucket (the same bucket the
-- onboarding flow uploads to), not public URLs: the screen resolves them with
-- `createSignedUrl`, and a path is useless to anyone who does not own the row.
alter table public.vehicles add column if not exists photo_front_url text;
alter table public.vehicles add column if not exists photo_back_url text;
alter table public.vehicles add column if not exists photo_plate_url text;

comment on column public.vehicles.photo_front_url is
  'Storage path (documents bucket) of the vehicle''s front photo. Null until uploaded.';
comment on column public.vehicles.photo_back_url is
  'Storage path (documents bucket) of the vehicle''s rear photo. Null until uploaded.';
comment on column public.vehicles.photo_plate_url is
  'Storage path (documents bucket) of the plate photo. Null until uploaded.';

-- ── 2. the ride PIN check ──────────────────────────────────────────────────
-- Returns one JSON object, never raises for a wrong PIN (a wrong PIN is a
-- normal answer, not an error):
--   ok           true only on a correct PIN
--   code         ok | wrong | locked | no_pin | forbidden | trip_not_found | unauthorized
--   remaining    attempts left before the lockout (0 while locked)
--   retry_after  seconds until the lockout ends (only when code = 'locked')
--
-- Rules, deliberately server-side:
--   * only the trip's captain (or an admin) may call it — a rider cannot brute
--     force their own PIN away;
--   * 3 wrong attempts lock the request for 60 seconds;
--   * a successful check clears both the counter and the lock;
--   * an expired lock resets the counter before evaluating the new attempt, so
--     the captain always gets a fresh three tries.
create or replace function public.verify_ride_pin(p_trip_id uuid, p_pin text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_request uuid;
  v_allowed boolean := false;
  v_pin text;
  v_attempts int := 0;
  v_locked timestamptz;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'code', 'unauthorized', 'remaining', 0);
  end if;

  select t.request_id, (t.captain_id = v_uid or public.is_admin())
    into v_request, v_allowed
    from public.trips t
   where t.id = p_trip_id;

  if v_request is null then
    return jsonb_build_object('ok', false, 'code', 'trip_not_found', 'remaining', 0);
  end if;

  if not coalesce(v_allowed, false) then
    return jsonb_build_object('ok', false, 'code', 'forbidden', 'remaining', 0);
  end if;

  select r.ride_pin, r.ride_pin_attempts, r.ride_pin_locked_until
    into v_pin, v_attempts, v_locked
    from public.requests r
   where r.id = v_request;

  if v_locked is not null and v_locked > now() then
    return jsonb_build_object(
      'ok', false,
      'code', 'locked',
      'remaining', 0,
      'retry_after', ceil(extract(epoch from (v_locked - now())))::int
    );
  end if;

  -- An expired lock gives a clean slate before this attempt is judged.
  if v_locked is not null then
    update public.requests
       set ride_pin_attempts = 0, ride_pin_locked_until = null
     where id = v_request;
    v_attempts := 0;
  end if;

  if v_pin is null or btrim(v_pin) = '' then
    return jsonb_build_object('ok', false, 'code', 'no_pin', 'remaining', 3 - v_attempts);
  end if;

  if v_pin = btrim(p_pin) then
    update public.requests
       set ride_pin_attempts = 0, ride_pin_locked_until = null
     where id = v_request;
    return jsonb_build_object('ok', true, 'code', 'ok', 'remaining', 3);
  end if;

  v_attempts := least(v_attempts + 1, 10);
  if v_attempts >= 3 then
    update public.requests
       set ride_pin_attempts = v_attempts,
           ride_pin_locked_until = now() + interval '60 seconds'
     where id = v_request;
    return jsonb_build_object('ok', false, 'code', 'locked', 'remaining', 0, 'retry_after', 60);
  end if;

  update public.requests set ride_pin_attempts = v_attempts where id = v_request;
  return jsonb_build_object('ok', false, 'code', 'wrong', 'remaining', 3 - v_attempts);
end;
$$;

revoke all on function public.verify_ride_pin(uuid, text) from public;
grant execute on function public.verify_ride_pin(uuid, text) to authenticated;

-- ── 3. the six Step 10 switches, dark ─────────────────────────────────────
-- Same shape every earlier screen migration used: the row exists so the admin
-- can flip it from `app_settings` without shipping a build. `do nothing` keeps
-- a value an operator already set.
insert into public.app_settings (key, value) values
  ('captain_pin_enabled',       'false'::jsonb),
  ('captain_trip_enabled',      'false'::jsonb),
  ('captain_vehicle_enabled',   'false'::jsonb),
  ('captain_stats_enabled',     'false'::jsonb),
  ('captain_withdraw_enabled',  'false'::jsonb),
  ('captain_dashboard_enabled', 'false'::jsonb)
on conflict (key) do nothing;

-- ── Verification ───────────────────────────────────────────────────────────
-- select column_name from information_schema.columns
--  where table_schema = 'public' and table_name = 'vehicles'
--    and column_name in ('photo_front_url', 'photo_back_url', 'photo_plate_url');
--   → 3 rows
--
-- select proname from pg_proc p join pg_namespace n on n.oid = p.pronamespace
--  where n.nspname = 'public' and proname = 'verify_ride_pin';
--   → 1 row
--
-- select has_function_privilege('authenticated',
--   'public.verify_ride_pin(uuid,text)', 'execute');
--   → true
