-- 20261207_guest_rider_complete.sql
-- Completes the "continue as guest" flow end to end.
--
-- The 20261206 commit stored guest rides with rider_id = NULL but never made
-- the schema or the policies accept that, so a guest could book (sometimes)
-- but could not track, cancel or confirm the ride. This migration:
--   * makes requests.rider_id nullable;
--   * lets RLS read/write guest rows (rider_id IS NULL) for anon + authenticated;
--   * makes notifications.user_id nullable and skips the notification insert
--     for guest rides inside captain_accept_request;
--   * lets the guest-facing RPCs (cancel_request, rider_confirm_delivery) run
--     for anon callers and treat a NULL rider as the (anonymous) owner;
--   * lets rate_trip succeed for a guest rider when both sides are NULL.

-- ---------- schema ----------
alter table public.requests alter column rider_id drop not null;
alter table public.notifications alter column user_id drop not null;

-- ---------- RLS: guest rows (rider_id IS NULL) ----------
drop policy if exists "rider reads own requests" on public.requests;
create policy "rider reads own requests" on public.requests for select
  using (rider_id = auth.uid() or rider_id is null
    or is_admin()
    or (status in ('searching', 'offered') and my_captain_verified())
    or exists (select 1 from offers o where o.request_id = requests.id and o.captain_id = auth.uid()));

drop policy if exists "rider creates requests" on public.requests;
create policy "rider creates requests" on public.requests for insert
  with check (rider_id = auth.uid() or rider_id is null);

drop policy if exists "rider updates own requests" on public.requests;
create policy "rider updates own requests" on public.requests for update
  using (rider_id = auth.uid() or rider_id is null or is_admin())
  with check (rider_id = auth.uid() or rider_id is null or is_admin());

drop policy if exists "read offers" on public.offers;
create policy "read offers" on public.offers for select
  using (captain_id = auth.uid() or is_admin()
    or exists (select 1 from requests r where r.id = offers.request_id
               and (r.rider_id = auth.uid() or r.rider_id is null)));

drop policy if exists "read trips" on public.trips;
create policy "read trips" on public.trips for select
  using (captain_id = auth.uid() or is_admin()
    or exists (select 1 from requests r where r.id = trips.request_id
               and (r.rider_id = auth.uid() or r.rider_id is null)));

drop policy if exists "read trip location" on public.trip_locations;
create policy "read trip location" on public.trip_locations for select
  using (exists (select 1 from trips t join requests r on r.id = t.request_id
                 where t.id = trip_locations.trip_id
                   and (t.captain_id = auth.uid() or r.rider_id = auth.uid()
                        or r.rider_id is null or is_admin())));

-- ---------- RPCs ----------
-- captain_accept_request: skip the rider notification for guest rides.
create or replace function public.captain_accept_request(p_request_id uuid, p_price numeric default null)
returns trips language plpgsql security definer set search_path = public as $$
declare
  v_request requests;
  v_trip trips;
  v_price numeric;
  v_verified boolean;
begin
  select docs_verified into v_verified from captain_profiles where user_id = auth.uid();
  if not coalesce(v_verified, false) then raise exception 'DOCS_NOT_APPROVED'; end if;

  select * into v_request from requests where id = p_request_id for update;
  if v_request.id is null then raise exception 'REQUEST_NOT_FOUND'; end if;
  if v_request.status not in ('searching', 'offered') then raise exception 'REQUEST_CLOSED'; end if;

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

  if v_request.rider_id is not null then
    insert into notifications (user_id, title, body, payload)
    values (v_request.rider_id, 'تم قبول طلبك', 'كابتن في الطريق إليك',
            jsonb_build_object('trip_id', v_trip.id, 'type', 'trip_accepted'));
  end if;
  return v_trip;
end $$;

-- cancel_request: treat a NULL rider as the anonymous owner.
create or replace function public.cancel_request(p_request_id uuid, p_reason text)
returns void
language plpgsql security definer set search_path = public as $$
declare
  v_request public.requests;
begin
  select * into v_request from public.requests where id = p_request_id for update;
  if v_request.id is null then raise exception 'REQUEST_NOT_FOUND'; end if;
  if v_request.rider_id is not null and v_request.rider_id <> auth.uid() then
    raise exception 'NOT_REQUEST_OWNER';
  end if;
  if v_request.status in ('completed', 'cancelled') then return; end if;

  update public.requests set status = 'cancelled' where id = p_request_id;
  update public.offers set status = 'rejected' where request_id = p_request_id and status = 'pending';
  update public.trips
     set cancel_reason = p_reason,
         status = 'cancelled',
         updated_at = now()
   where request_id = p_request_id
     and completed_at is null;
end $$;

-- rider_confirm_delivery: treat a NULL rider as the anonymous owner.
create or replace function public.rider_confirm_delivery(p_trip_id uuid) returns trips
language plpgsql security definer set search_path = public as $$
declare
  v_trip trips;
  v_rider uuid;
begin
  select * into v_trip from trips where id = p_trip_id for update;
  if v_trip.id is null then raise exception 'TRIP_NOT_FOUND'; end if;
  select rider_id into v_rider from requests where id = v_trip.request_id;
  if v_rider is not null and v_rider <> auth.uid() then raise exception 'NOT_REQUEST_OWNER'; end if;

  update trips set completed_at = coalesce(completed_at, now()), status = 'completed', updated_at = now()
    where id = p_trip_id returning * into v_trip;
  update requests set status = 'completed' where id = v_trip.request_id;
  return v_trip;
end $$;

-- rate_trip: allow a guest (both sides NULL) to rate as the rider.
create or replace function public.rate_trip(p_trip_id uuid, p_stars int, p_comment text default null)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_trip trips;
  v_request requests;
  v_to uuid;
  v_is_rider boolean;
begin
  if p_stars < 1 or p_stars > 5 then raise exception 'INVALID_STARS'; end if;
  select * into v_trip from trips where id = p_trip_id;
  if v_trip.id is null then raise exception 'TRIP_NOT_FOUND'; end if;
  if v_trip.completed_at is null then raise exception 'TRIP_NOT_DELIVERED'; end if;
  select * into v_request from requests where id = v_trip.request_id;

  v_is_rider := (v_request.rider_id is not null and auth.uid() = v_request.rider_id)
             or (v_request.rider_id is null and auth.uid() is null);

  if v_is_rider then
    v_to := v_trip.captain_id;
    update trips set rider_rating = p_stars where id = p_trip_id;
  elsif auth.uid() = v_trip.captain_id then
    v_to := v_request.rider_id;
    update trips set captain_rating = p_stars where id = p_trip_id;
  else
    raise exception 'NOT_ALLOWED';
  end if;

  -- Guest riders have no user row, so the aggregate rating tables cannot be
  -- updated for them; only the trip's rider_rating is stored.
  if auth.uid() is not null and v_to is not null then
    insert into ratings (trip_id, from_user, to_user, stars, comment)
    values (p_trip_id, auth.uid(), v_to, p_stars, p_comment)
    on conflict (trip_id, from_user) do nothing;

    update users set
      rating = round((select avg(stars)::numeric from ratings where to_user = v_to), 2),
      ratings_count = (select count(*) from ratings where to_user = v_to)
    where id = v_to;
  end if;
end $$;

-- ---------- privileges: guest callers ----------
grant execute on function public.cancel_request(uuid, text) to anon, authenticated;
grant execute on function public.rider_confirm_delivery(uuid) to anon, authenticated;
grant execute on function public.rate_trip(uuid, int, text) to anon, authenticated;
grant execute on function public.captain_accept_request(uuid, numeric) to authenticated;