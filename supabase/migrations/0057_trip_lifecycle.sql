-- ═══════════════════════════════════════════════════════════════════════════
-- 0057 — Ride lifecycle: persist the trip stage and gate every transition
-- ═══════════════════════════════════════════════════════════════════════════
--
-- Reported bug: after a captain accepts a ride, tapping «لقد وصلت» (arrived)
-- does nothing — the screen stays exactly as it was.
--
-- Root cause (diagnosed on the schema, not guessed):
--   * `public.trips` (0001) has NO `status` column. The enum `trip_status`
--     exists, `advance_trip(p_trip_id uuid, p_status trip_status)` takes a stage
--     as a parameter, and the Flutter model reads `map['status']` — but the
--     function only wrote a timestamp and never stored the stage, and there was
--     nowhere to store it.
--   * `Trip.fromMap` therefore always fell back to `TripStatus.accepted`
--     (`enumByName(..., TripStatus.accepted)`), so after a successful
--     `advance_trip('arrived')` the stream delivered the same-looking row and
--     the screen rebuilt the same «لقد وصلت» button. `started` — and with it
--     `delivered` and completion — was unreachable from the UI.
--   * A second, independent break sat behind it: the «تم التسليم» button called
--     `complete_trip` directly, which raises `TRIP_NOT_DELIVERED` unless
--     `advance_trip('delivered')` ran first. Nothing did.
--
-- This migration makes the database own the stage, enforces the allowed graph
-- server-side, and closes the anti-fraud gaps the UI used to carry alone:
--
--   accepted → arriving → arrived → started → delivered → completed
--   searching/accepted/arrived/started → cancelled
--
-- Rules enforced here (never in the UI only):
--   1. only the trip's captain (or an admin) drives the trip;
--   2. `started` requires a fresh, successful `verify_ride_pin` for the ride;
--   3. `delivered` requires at least 2 minutes of `started_at` age;
--   4. a cancelled or finished trip cannot move again;
--   5. `complete_trip` is idempotent and refuses a trip that never started;
--   6. one captain never holds two live rides at once (partial unique index).
--
-- Idempotent and re-runnable: `add column if not exists`, `create or replace`,
-- guarded index creation. Nothing is dropped or truncated.

-- ── 1. the missing column ──────────────────────────────────────────────────
alter table public.trips add column if not exists status public.trip_status;

-- Backfill from the timestamps that *were* written, newest stage first. A row
-- with a cancel_reason was cancelled by `cancel_request`; a row with a
-- completed_at was closed by `advance_trip('delivered')` or rider confirmation.
update public.trips
   set status = case
         when cancel_reason is not null then 'cancelled'::public.trip_status
         when completed_at is not null then 'completed'::public.trip_status
         when started_at is not null then 'started'::public.trip_status
         when arrived_at is not null then 'arrived'::public.trip_status
         else 'accepted'::public.trip_status
       end
 where status is null;

alter table public.trips alter column status set default 'accepted'::public.trip_status;
alter table public.trips alter column status set not null;

comment on column public.trips.status is
  'Stage of the ride, owned by advance_trip/complete_trip/cancel_request since 0057. '
  'The timestamps (arrived_at/started_at/completed_at) are the audit trail, not the state.';

-- ── 2. the PIN marker ──────────────────────────────────────────────────────
-- `verify_ride_pin` already owns the three attempts and the 60-second lockout.
-- On success it now leaves a short-lived marker, and `started` requires one, so
-- a captain cannot skip the PIN by calling advance_trip directly. Single use:
-- the transition clears it.
alter table public.requests add column if not exists ride_pin_verified_at timestamptz;

comment on column public.requests.ride_pin_verified_at is
  'Set by verify_ride_pin on a correct PIN; required (and cleared) by advance_trip(started).';

-- ── 3. verify_ride_pin: record the successful check ────────────────────────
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
    -- 0057: the marker `advance_trip('started')` insists on.
    update public.requests
       set ride_pin_attempts = 0,
           ride_pin_locked_until = null,
           ride_pin_verified_at = now()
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

-- ── 4. advance_trip: validate the graph, then store the stage ──────────────
create or replace function public.advance_trip(p_trip_id uuid, p_status public.trip_status)
returns public.trips
language plpgsql
security definer
set search_path = public
as $$
declare
  v_trip public.trips;
  v_now timestamptz := now();
  v_min_ride interval := interval '2 minutes';
begin
  if auth.uid() is null then
    raise exception 'UNAUTHORIZED';
  end if;

  select * into v_trip from public.trips where id = p_trip_id for update;
  if v_trip.id is null then
    raise exception 'TRIP_NOT_FOUND';
  end if;
  if v_trip.captain_id <> auth.uid() and not public.is_admin() then
    raise exception 'NOT_TRIP_CAPTAIN';
  end if;

  -- Rule 4: a dead trip never moves again.
  if v_trip.status = 'cancelled' then
    raise exception 'TRIP_CANCELLED';
  end if;
  if v_trip.status = 'completed' and p_status <> 'completed'::public.trip_status then
    raise exception 'TRIP_ALREADY_FINISHED';
  end if;

  -- ── accepted → arriving ──
  if p_status = 'arriving' then
    if v_trip.status not in ('accepted', 'arriving') then
      raise exception 'INVALID_TRANSITION'
        using detail = format('current=%s requested=%s', v_trip.status, p_status);
    end if;
    update public.trips
       set status = 'arriving',
           accepted_at = coalesce(accepted_at, v_now),
           updated_at = v_now
     where id = p_trip_id
    returning * into v_trip;

  -- ── accepted/arriving → arrived  (the button that was broken) ──
  elsif p_status = 'arrived' then
    if v_trip.status not in ('accepted', 'arriving', 'arrived') then
      raise exception 'INVALID_TRANSITION'
        using detail = format('current=%s requested=%s', v_trip.status, p_status);
    end if;
    update public.trips
       set status = 'arrived',
           arrived_at = coalesce(arrived_at, v_now),
           accepted_at = coalesce(accepted_at, v_now),
           updated_at = v_now
     where id = p_trip_id
    returning * into v_trip;

  -- ── arrived → started  (rule 2: a fresh PIN, single use) ──
  elsif p_status = 'started' then
    if v_trip.status = 'started' then
      return v_trip;                       -- idempotent: never asks for a second PIN
    end if;
    if v_trip.status <> 'arrived' then
      raise exception 'INVALID_TRANSITION'
        using detail = format('current=%s requested=%s', v_trip.status, p_status);
    end if;
    if not exists (
      select 1 from public.requests r
       where r.id = v_trip.request_id
         and r.ride_pin_verified_at is not null
         and r.ride_pin_verified_at > v_now - interval '10 minutes'
    ) then
      raise exception 'PIN_NOT_VERIFIED';
    end if;

    update public.trips
       set status = 'started',
           started_at = coalesce(started_at, v_now),
           updated_at = v_now
     where id = p_trip_id
    returning * into v_trip;

    update public.requests
       set status = 'in_progress',
           ride_pin_verified_at = null   -- single use
     where id = v_trip.request_id;

  -- ── started → delivered  (rule 3: the ride must have lasted) ──
  elsif p_status = 'delivered' then
    if v_trip.status = 'delivered' or v_trip.completed_at is not null then
      return v_trip;                       -- idempotent
    end if;
    if v_trip.status <> 'started' then
      raise exception 'INVALID_TRANSITION'
        using detail = format('current=%s requested=%s', v_trip.status, p_status);
    end if;
    if v_trip.started_at is null or v_now - v_trip.started_at < v_min_ride then
      raise exception 'TOO_EARLY_TO_COMPLETE';
    end if;

    update public.trips
       set status = 'delivered',
           completed_at = coalesce(completed_at, v_now),
           updated_at = v_now
     where id = p_trip_id
    returning * into v_trip;

  else
    -- 'completed' is `complete_trip`'s job, 'cancelled' is `cancel_request`'s.
    raise exception 'INVALID_TRANSITION'
      using detail = format('advance_trip cannot set %s', p_status);
  end if;

  return v_trip;
end;
$$;

-- ── 5. complete_trip: refuse an unstarted trip, charge once ────────────────
create or replace function public.complete_trip(p_trip_id uuid, p_final_price numeric default null)
returns public.trips
language plpgsql
security definer
set search_path = public
as $$
declare
  v_trip public.trips;
  v_rate numeric;
  v_amount numeric;
  v_wallet public.wallets;
begin
  select * into v_trip from public.trips where id = p_trip_id for update;
  if v_trip.id is null then
    raise exception 'TRIP_NOT_FOUND';
  end if;
  if v_trip.captain_id <> auth.uid() and not public.is_admin() then
    raise exception 'NOT_ALLOWED';
  end if;

  -- Idempotent: charge once, however many times the client retries. Keyed on
  -- the ledger, not on `status`, so a trip the rider confirmed first (which
  -- jumps straight to completed) is still charged exactly once.
  if exists (
    select 1 from public.transactions
     where trip_id = p_trip_id and type = 'commission'
  ) then
    return v_trip;
  end if;

  -- Rule 5: the ride must have been delivered (and therefore started).
  if v_trip.started_at is null then
    raise exception 'TRIP_NOT_STARTED';
  end if;
  if v_trip.completed_at is null then
    raise exception 'TRIP_NOT_DELIVERED';
  end if;

  v_rate := public.commission_rate_for(v_trip.captain_id);
  v_amount := round(coalesce(p_final_price, v_trip.final_price, 0) * v_rate / 100.0, 2);

  update public.trips
     set final_price = coalesce(p_final_price, final_price),
         commission_rate = v_rate,
         commission_amount = v_amount,
         status = 'completed',
         updated_at = now()
   where id = p_trip_id
  returning * into v_trip;

  update public.requests set status = 'completed' where id = v_trip.request_id;

  insert into public.wallets (user_id, balance) values (v_trip.captain_id, 0)
  on conflict (user_id) do nothing;
  update public.wallets set balance = balance - v_amount, updated_at = now()
   where user_id = v_trip.captain_id returning * into v_wallet;

  insert into public.transactions (user_id, trip_id, type, amount, status, note)
  values (v_trip.captain_id, p_trip_id, 'commission', -v_amount, 'completed',
          'عمولة المنصة على الرحلة');

  insert into public.transactions (user_id, trip_id, type, amount, status, note)
  values (v_trip.captain_id, p_trip_id, 'trip_earning',
          coalesce(v_trip.final_price, 0) - v_amount, 'completed',
          'صافي أرباح الرحلة (تحصيل نقدي)');

  perform public.refresh_captain_level(v_trip.captain_id);
  return v_trip;
end;
$$;

-- ── 6. cancellation keeps the stage truthful ───────────────────────────────
create or replace function public.cancel_request(p_request_id uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_request public.requests;
  v_recent int;
begin
  select * into v_request from public.requests where id = p_request_id for update;
  if v_request.id is null then raise exception 'REQUEST_NOT_FOUND'; end if;
  if v_request.rider_id <> auth.uid() then raise exception 'NOT_REQUEST_OWNER'; end if;
  if v_request.status in ('completed', 'cancelled') then return; end if;

  update public.requests set status = 'cancelled' where id = p_request_id;
  update public.offers set status = 'rejected' where request_id = p_request_id and status = 'pending';
  update public.trips
     set cancel_reason = p_reason,
         status = 'cancelled',
         updated_at = now()
   where request_id = p_request_id
     and completed_at is null;

  select count(*) into v_recent from public.requests
   where rider_id = auth.uid() and status = 'cancelled'
     and created_at > now() - interval '7 days';
  if v_recent >= 3 then
    update public.users set rating = greatest(1, rating - 0.2) where id = auth.uid();
  end if;
end;
$$;

-- ── 7. rider confirmation closes the stage too ─────────────────────────────
create or replace function public.rider_confirm_delivery(p_trip_id uuid)
returns public.trips
language plpgsql
security definer
set search_path = public
as $$
declare
  v_trip public.trips;
  v_rider uuid;
begin
  select * into v_trip from public.trips where id = p_trip_id for update;
  if v_trip.id is null then raise exception 'TRIP_NOT_FOUND'; end if;
  select rider_id into v_rider from public.requests where id = v_trip.request_id;
  if v_rider <> auth.uid() then raise exception 'NOT_REQUEST_OWNER'; end if;

  update public.trips
     set completed_at = coalesce(completed_at, now()),
         status = 'completed',
         updated_at = now()
   where id = p_trip_id
  returning * into v_trip;
  update public.requests set status = 'completed' where id = v_trip.request_id;
  return v_trip;
end;
$$;

-- ── 8. one live ride per captain (rule 6) ──────────────────────────────────
-- 'delivered' is deliberately excluded: a trip waiting to be closed must not
-- lock the captain out of the next request (`complete_trip` closes it).
do $$
begin
  if not exists (
    select 1 from pg_class c join pg_namespace n on n.oid = c.relnamespace
     where n.nspname = 'public' and c.relname = 'trips_one_active_per_captain'
  ) then
    begin
      create unique index trips_one_active_per_captain
        on public.trips (captain_id)
        where status in ('accepted', 'arriving', 'arrived', 'started');
    exception when unique_violation then
      raise notice 'trips_one_active_per_captain not created: a captain already holds two live rides; clean them up and re-run 0057';
    end;
  end if;
end $$;

-- ── 9. privileges ──────────────────────────────────────────────────────────
-- Postgres grants EXECUTE to PUBLIC on every new function; the client only ever
-- needs `authenticated`. (`anon` calling these hits the auth.uid() guard, but it
-- should not be reachable at all.)
revoke all on function public.advance_trip(uuid, public.trip_status) from public;
revoke all on function public.complete_trip(uuid, numeric) from public;
revoke all on function public.verify_ride_pin(uuid, text) from public;
revoke all on function public.cancel_request(uuid, text) from public;
revoke all on function public.rider_confirm_delivery(uuid) from public;

grant execute on function public.advance_trip(uuid, public.trip_status) to authenticated;
grant execute on function public.complete_trip(uuid, numeric) to authenticated;
grant execute on function public.verify_ride_pin(uuid, text) to authenticated;
grant execute on function public.cancel_request(uuid, text) to authenticated;
grant execute on function public.rider_confirm_delivery(uuid) to authenticated;

-- ── 10. verification — run after applying, every row must be OK ────────────
--
-- select 'trips.status exists' as check,
--        exists (select 1 from information_schema.columns
--                 where table_schema='public' and table_name='trips' and column_name='status') as ok
-- union all
-- select 'ride_pin_verified_at exists',
--        exists (select 1 from information_schema.columns
--                 where table_schema='public' and table_name='requests'
--                   and column_name='ride_pin_verified_at')
-- union all
-- select 'no trip without a stage', not exists (select 1 from public.trips where status is null)
-- union all
-- select 'advance_trip stores the stage',
--        (select prosrc like '%set status = ''arrived''%' from pg_proc
--          where proname='advance_trip')
-- union all
-- select 'advance_trip requires the PIN marker',
--        (select prosrc like '%PIN_NOT_VERIFIED%' from pg_proc where proname='advance_trip')
-- union all
-- select 'advance_trip enforces 2 minutes',
--        (select prosrc like '%TOO_EARLY_TO_COMPLETE%' from pg_proc where proname='advance_trip')
-- union all
-- select 'complete_trip charges once',
--        (select prosrc like '%if v_trip.status = ''completed'' then%' from pg_proc where proname='complete_trip')
-- union all
-- select 'one live ride index',
--        exists (select 1 from pg_class where relname='trips_one_active_per_captain')
-- union all
-- select 'anon cannot execute advance_trip',
--        not has_function_privilege('anon','public.advance_trip(uuid, public.trip_status)','execute');
