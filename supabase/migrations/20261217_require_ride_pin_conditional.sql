-- 20261217 — Make advance_trip('started') require a PIN only when the rider
-- enabled `require_ride_pin` in their safety settings (recorded in
-- requests.safety_snapshot). Riders who disable the switch can start without
-- a PIN; the default (snapshot missing or true) keeps the PIN mandatory.

create or replace function public.advance_trip(p_trip_id uuid, p_status public.trip_status)
returns public.trips
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_now timestamptz := now();
  v_trip public.trips;
  v_min_ride interval := interval '2 minutes';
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

  -- started -> delivered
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

    update public.trips
       set status = 'delivered',
           completed_at = coalesce(completed_at, v_now),
           updated_at = v_now
     where id = p_trip_id
    returning * into v_trip;

    update public.requests
       set status = 'completed'
     where id = v_trip.request_id;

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