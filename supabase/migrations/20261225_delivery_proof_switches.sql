-- 20261225_delivery_proof_switches.sql
--
-- Two switches for delivery proof — the photo and the rider's code — each owned
-- by the admin panel as a master, and by the rider in safety settings. The admin
-- outranks the rider: if the admin turns one off, nobody is asked even when the
-- rider has it on. Both default to required, so a delivery that needed a photo
-- or a code before this migration still needs it.
--
-- His words, 24 Dec: «عايز اخلى تاكيد الصورة بردة يتحكم فية الادمن سواء تفعيل او
-- اغلاق وان يكون فى اعدادات البرنامج للمستخدم».
--
-- The rider's half is a column and an app screen; the admin's half is a row and
-- a panel switch. Both sides must land together: a master that is off while the
-- app still draws the step leaves a captain staring at a photo he does not owe.

-- ── 1. The admin's two masters ───────────────────────────────────────────────
insert into public.app_settings (key, value, value_type, category, label_ar, description_ar, is_public)
values
  ('delivery_photo_required', 'true'::jsonb, 'boolean', 'trip', 'صورة التسليم مطلوبة',
   'لما تتقفل، مفيش مندوب بيتطلب منه صورة وهو بيسلّم، حتى لو المستخدم مختار إنها مطلوبة.', true),
  ('delivery_code_required', 'true'::jsonb, 'boolean', 'trip', 'كود التسليم مطلوب',
   'لما تتقفل، مفيش كود بيتطلب من العميل عند التسليم، حتى لو المستخدم مختار إنه مطلوب.', true)
on conflict (key) do nothing;

-- ── 2. The rider's half for the photo (the code column already exists) ───────
alter table public.user_safety_settings
  add column if not exists require_delivery_photo boolean not null default true;

comment on column public.user_safety_settings.require_delivery_photo is
  'The rider''s own choice for the delivery photo. The admin master in app_settings outranks it.';

-- ── 3. One place that answers each question ─────────────────────────────────
create or replace function public.delivery_photo_required(p_trip_id uuid)
returns boolean
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_trip public.trips;
  v_master boolean;
begin
  select * into v_trip from public.trips where id = p_trip_id;
  if v_trip.id is null then
    return true;
  end if;
  -- Only the trip's captain, or an admin, needs the answer.
  if not (v_trip.captain_id = auth.uid() or public.is_admin()) then
    return true;
  end if;

  select (value #>> '{}')::boolean into v_master
    from public.app_settings where key = 'delivery_photo_required';
  -- The admin's master switch, when it is off, ends the question.
  if v_master is not null and v_master = false then
    return false;
  end if;

  return coalesce(
    (
      select (r.safety_snapshot ->> 'require_delivery_photo')::boolean
      from public.requests r
      where r.id = v_trip.request_id
    ),
    (
      select s.require_delivery_photo
      from public.user_safety_settings s
      join public.requests r on r.rider_id = s.user_id
      where r.id = v_trip.request_id
    ),
    true
  );
end;
$$;

revoke all on function public.delivery_photo_required(uuid) from public, anon;
grant execute on function public.delivery_photo_required(uuid) to authenticated;

create or replace function public.delivery_code_required(p_trip_id uuid)
returns boolean
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_trip public.trips;
  v_master boolean;
begin
  select * into v_trip from public.trips where id = p_trip_id;
  if v_trip.id is null then
    return true;
  end if;
  if not (v_trip.captain_id = auth.uid() or public.is_admin()) then
    return true;
  end if;

  select (value #>> '{}')::boolean into v_master
    from public.app_settings where key = 'delivery_code_required';
  if v_master is not null and v_master = false then
    return false;
  end if;

  return coalesce(
    (
      select (r.safety_snapshot ->> 'require_delivery_code')::boolean
      from public.requests r
      where r.id = v_trip.request_id
    ),
    (
      select s.require_delivery_code
      from public.user_safety_settings s
      join public.requests r on r.rider_id = s.user_id
      where r.id = v_trip.request_id
    ),
    true
  );
end;
$$;

-- ── 4. The delivery step asks both questions, in one place ──────────────────
create or replace function public.advance_trip(p_trip_id uuid, p_status public.trip_status)
returns public.trips
language plpgsql
security definer
set search_path = public, pg_temp
as $$

  declare
  v_uid uuid := auth.uid();
  v_now timestamptz := now();
  v_trip public.trips;
  v_min_ride interval := interval '2 minutes';
  v_require_code boolean;
  begin
  if v_uid is null then
  raise exception 'unauthorized';
  end if;

  select * into v_trip from public.trips where id = p_trip_id for update;
  if not found then
  raise exception 'TRIP_NOT_FOUND';
  end if;

  -- Only the trip's captain (or an admin) drives the trip.
  if not (v_trip.captain_id = v_uid or public.is_admin()) then
  raise exception 'FORBIDDEN';
  end if;

  if v_trip.status = 'cancelled' then
  raise exception 'TRIP_CANCELLED';
  end if;
  if v_trip.status = 'completed' and p_status <> 'completed'::public.trip_status then
  raise exception 'TRIP_ALREADY_FINISHED';
  end if;

  -- accepted -> arriving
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

  -- accepted/arriving -> arrived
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

  -- arrived -> started  (PIN required only if rider enabled require_ride_pin)
  elsif p_status = 'started' then
  if v_trip.status = 'started' then
  return v_trip;
  end if;
  if v_trip.status <> 'arrived' then
  raise exception 'INVALID_TRANSITION'
  using detail = format('current=%s requested=%s', v_trip.status, p_status);
  end if;
  if coalesce((
  select (r.safety_snapshot->>'require_ride_pin')::boolean
  from public.requests r
  where r.id = v_trip.request_id
  ), true) then
  if not exists (
  select 1 from public.requests r
  where r.id = v_trip.request_id
  and r.ride_pin_verified_at is not null
  and r.ride_pin_verified_at > v_now - interval '10 minutes'
  ) then
  raise exception 'PIN_NOT_VERIFIED';
  end if;
  end if;

  update public.trips
  set status = 'started',
  started_at = coalesce(started_at, v_now),
  updated_at = v_now
  where id = p_trip_id
  returning * into v_trip;

  update public.requests
  set status = 'in_progress',
  ride_pin_verified_at = null
  where id = v_trip.request_id;

  -- started -> delivered  (0073: a photo AND the rider's code, both verified)
  elsif p_status = 'delivered' then
  if v_trip.status = 'delivered' or v_trip.completed_at is not null then
  return v_trip;
  end if;
  if v_trip.status <> 'started' then
  raise exception 'INVALID_TRANSITION'
  using detail = format('current=%s requested=%s', v_trip.status, p_status);
  end if;
  if v_trip.started_at is null or v_now - v_trip.started_at < v_min_ride then
  raise exception 'TOO_EARLY_TO_COMPLETE';
  end if;
  -- 20261225: the photo is a switch, not a law. The admin's master switch wins
  -- over the rider's own choice, and both default to required — a delivery that
  -- used to need a picture still needs one unless someone said otherwise.
  if public.delivery_photo_required(v_trip.id)
  and (v_trip.proof_photo_url is null or btrim(v_trip.proof_photo_url) = '') then
  raise exception 'PROOF_REQUIRED'
  using hint = 'attach the delivery photo with attach_trip_proof first';
  end if;
  -- 0075: the code is optional per rider. The snapshot frozen at booking
  -- wins; a request that never wrote one (market orders, older rows) falls
  -- back to the rider's live switch, then to required.
  -- The admin master, then the snapshot frozen at booking, then the rider's live
  -- switch, then required. delivery_code_required() holds that order in one place.
  v_require_code := public.delivery_code_required(v_trip.id);
  if v_require_code and not exists (
  select 1 from public.delivery_codes c
  where c.request_id = v_trip.request_id
  and c.verified_at is not null
  and c.verified_at > v_now - interval '10 minutes'
  ) then
  raise exception 'DELIVERY_CODE_NOT_VERIFIED'
  using hint = 'the rider''s code must pass verify_delivery_code first';
  end if;

  update public.trips
  set status = 'delivered',
  completed_at = coalesce(completed_at, v_now),
  updated_at = v_now
  where id = p_trip_id
  returning * into v_trip;

  update public.requests
  set status = 'completed'
  where id = v_trip.request_id;

  -- Single use: a second delivery on the same request needs a fresh code.
  update public.delivery_codes
  set verified_at = null
  where request_id = v_trip.request_id;

  -- any live stage -> cancelled
  elsif p_status = 'cancelled' then
  if v_trip.status in ('completed', 'cancelled') then
  raise exception 'TRIP_ALREADY_FINISHED';
  end if;
  update public.trips
  set status = 'cancelled',
  cancel_reason = coalesce(cancel_reason, 'cancelled'),
  updated_at = v_now
  where id = p_trip_id
  returning * into v_trip;

  update public.requests
  set status = 'cancelled'
  where id = v_trip.request_id;
  else
  raise exception 'INVALID_STATUS'
  using detail = format('requested=%s', p_status);
  end if;

  return v_trip;
  end;

$$;
