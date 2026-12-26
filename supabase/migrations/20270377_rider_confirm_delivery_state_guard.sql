-- ===========================================================================
-- 20270377_rider_confirm_delivery_state_guard.sql - a trip is completed only
-- from a state that can be completed
-- ===========================================================================
-- STATUS: rewritten from production, not from the patch it came in as.
--
-- The patch that carried this (`20270154_rider_confirm_delivery_guard.sql`,
-- numbered far below the applied head) assumed production's function let any
-- signed-in stranger confirm a guest ride. Production does not: its guest path
-- requires `v_trip.captain_id = auth.uid()`. Read back with
-- `pg_get_functiondef('public.rider_confirm_delivery(uuid)'::regprocedure)` on
-- 26 Dec, production's owner check is:
--
--   if not (v_rider = auth.uid()
--           or (v_rider is null and v_trip.captain_id = auth.uid())
--           or public.is_admin()) then raise exception 'NOT_REQUEST_OWNER';
--
-- So the owner half of the patch is not needed and is not applied: production
-- wins where the two differ, as the patch's own header instructs. What
-- production genuinely lacks is a state guard, and that is the whole of this
-- migration: a `cancelled` trip, or one still `accepted`, can be marked
-- completed today and the request follows it.
--
-- One more narrow fix rides along, and it is the same defect one line down: the
-- request update is unconditional, so completing a trip whose request was
-- cancelled puts a cancelled request back to `completed`. It now leaves a
-- cancelled or completed request alone.

create or replace function public.rider_confirm_delivery(p_trip_id uuid)
returns public.trips
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_trip public.trips;
  v_rider uuid;
begin
  select * into v_trip from public.trips where id = p_trip_id for update;
  if v_trip.id is null then raise exception 'TRIP_NOT_FOUND'; end if;

  -- The guard production is missing. 'arrived' is included because the shipping
  -- flows pass through it on the way to 'delivered'; 'accepted' and 'arriving'
  -- are too early to be a finished ride.
  if v_trip.status not in ('arrived', 'started', 'delivered') then
    raise exception 'TRIP_NOT_COMPLETABLE'
      using hint = format('trip status is %s', v_trip.status);
  end if;

  select rider_id into v_rider from public.requests where id = v_trip.request_id;
  if not (v_rider = auth.uid()
          or (v_rider is null and v_trip.captain_id = auth.uid())
          or public.is_admin()) then
    raise exception 'NOT_REQUEST_OWNER';
  end if;

  update public.trips
     set completed_at = coalesce(completed_at, now()),
         status = 'completed',
         updated_at = now()
   where id = p_trip_id
  returning * into v_trip;

  update public.requests
     set status = 'completed'
   where id = v_trip.request_id
     and status not in ('cancelled', 'completed');

  return v_trip;
end;
$function$;
