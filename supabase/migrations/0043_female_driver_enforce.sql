-- Phase 12 Part F — F0.2 / DEBT-033: «سائقات فقط» becomes a database rule.
--
-- The rider's switch lives in `user_safety_settings.female_driver_only` (0032)
-- and `eligible_captains_for_ride()` already computes the right set. Nothing
-- called it, so the switch was decoration: any docs-verified captain could take
-- the ride. Enforcement belongs here, in the one function that turns a request
-- into a trip, because a UI filter (a) can be bypassed by calling the RPC
-- directly and (b) would let an ineligible captain race a qualifying one.
--
-- Contract kept exactly as 0007 so the Flutter client keeps working:
--   returns trips  — the accepted `trips` row
--   raises         — DOCS_NOT_APPROVED / REQUEST_NOT_FOUND / REQUEST_CLOSED
--   adds           — female_driver_required when the rider asked for a woman and
--                    the caller is not female-verified
--
-- Error shape: the client's `AppException.backend` surfaces the raised message,
-- so the code is the message (`female_driver_required`), with the Arabic copy in
-- `hint`. Returning a jsonb error object instead would break `Trip.fromMap` on
-- the success path and every existing caller, so the exception contract stays.
--
-- Product decision (2026-11-26): the ride is still created when no female
-- captain is online. The male captain is rejected at accept time and the rider
-- keeps waiting; the «لا سائقات متاحات» banner is a Part G UI task.

-- Drift found on the live project (2026-11-26): a one-argument
-- `captain_accept_request(uuid) returns jsonb` existed there and is created by
-- no migration. Its body was the F0.2 sketch (it returns on the error paths and
-- falls off the end otherwise), and because both overloads accept a single
-- p_request_id, every RPC call failed with 42725 "function is not unique" —
-- ride acceptance was broken. The real contract is the (uuid, numeric) function
-- below, so the stub is removed idempotently.
drop function if exists public.captain_accept_request(uuid);

create or replace function captain_accept_request(p_request_id uuid, p_price numeric default null)
returns trips language plpgsql security definer set search_path = public as $$
declare
  v_request requests;
  v_trip trips;
  v_price numeric;
  v_verified boolean;
  v_captain_is_female boolean;
  v_female_only boolean;
begin
  select docs_verified, is_female_verified
    into v_verified, v_captain_is_female
    from captain_profiles where user_id = auth.uid();
  if not coalesce(v_verified, false) then raise exception 'DOCS_NOT_APPROVED'; end if;

  -- Lock first, then read the rider preference from the locked row: the rider
  -- may turn the switch off between the read and the accept otherwise.
  select * into v_request from requests where id = p_request_id for update;
  if v_request.id is null then raise exception 'REQUEST_NOT_FOUND'; end if;
  if v_request.status not in ('searching', 'offered') then raise exception 'REQUEST_CLOSED'; end if;

  select female_driver_only into v_female_only
    from user_safety_settings
   where user_id = v_request.rider_id;

  if coalesce(v_female_only, false) and not coalesce(v_captain_is_female, false) then
    raise exception 'female_driver_required'
      using hint = 'الراكبة تفضل سائقة. هذه الرحلة غير متاحة لك.',
            detail = 'FEMALE_DRIVER_ONLY';
  end if;

  v_price := coalesce(p_price, nullif(v_request.rider_price, 0), v_request.suggested_price);

  update requests set status = 'accepted' where id = p_request_id;
  update offers set status = 'rejected' where request_id = p_request_id and status = 'pending';

  insert into offers (request_id, captain_id, price, status)
  values (p_request_id, auth.uid(), v_price, 'accepted')
  on conflict (request_id, captain_id) do update set price = excluded.price, status = 'accepted';

  insert into trips (request_id, captain_id, final_price, commission_rate, distance_km, duration_min)
  values (p_request_id, auth.uid(), v_price, commission_rate_for(auth.uid()),
          v_request.distance_km, v_request.duration_min)
  returning * into v_trip;

  insert into notifications (user_id, title, body, payload)
  values (v_request.rider_id, 'تم قبول طلبك', 'كابتن في الطريق إليك',
          jsonb_build_object('trip_id', v_trip.id, 'type', 'trip_accepted'));
  return v_trip;
end $$;

comment on function captain_accept_request(uuid, numeric) is
  'Accepts a rider asking price and creates the trip. Rejects a non-female-verified captain when the rider set female_driver_only (DEBT-033, 0043).';

grant execute on function captain_accept_request(uuid, numeric) to authenticated;
