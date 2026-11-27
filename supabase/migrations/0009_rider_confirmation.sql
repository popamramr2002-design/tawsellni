-- Tawsellni — rider confirms receipt when the captain has not closed the trip yet.
create or replace function rider_confirm_delivery(p_trip_id uuid) returns trips
language plpgsql security definer set search_path = public as $$
declare
  v_trip trips;
  v_rider uuid;
begin
  select * into v_trip from trips where id = p_trip_id for update;
  if v_trip.id is null then raise exception 'TRIP_NOT_FOUND'; end if;
  select rider_id into v_rider from requests where id = v_trip.request_id;
  if v_rider <> auth.uid() then raise exception 'NOT_REQUEST_OWNER'; end if;

  update trips set completed_at = coalesce(completed_at, now()) where id = p_trip_id
  returning * into v_trip;
  update requests set status = 'completed' where id = v_trip.request_id;
  return v_trip;
end $$;

grant execute on function rider_confirm_delivery(uuid) to authenticated;
