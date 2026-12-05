-- Tawsellni — transactional business logic (RPCs used by the Flutter app and the admin dashboard)
-- Everything that moves money, commission or level state runs server-side.

-- Default company commission (percentage of final price) before the level discount.
create or replace function company_commission_rate() returns numeric
language sql immutable as $$ select 10::numeric $$;

-- Commission rate for a captain after applying their monthly level discount.
create or replace function commission_rate_for(p_captain uuid) returns numeric
language sql stable security definer set search_path = public as $$
  select greatest(0, company_commission_rate() - captain_level_discount(p_captain));
$$;

-- Recompute a captain's level from monthly trips/complaints and the levels table.
-- 0058: levels.city_id is nullable (null = applies everywhere); nothing in the
-- schema stores a captain's city, so only global levels are resolved.
create or replace function refresh_captain_level(p_captain uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_trips int;
  v_complaints int;
  v_level uuid;
begin
  select count(*) into v_trips
    from trips where captain_id = p_captain and completed_at >= date_trunc('month', now());
  select count(*) into v_complaints
    from complaints c join trips t on t.id = c.trip_id
   where t.captain_id = p_captain and c.created_at >= date_trunc('month', now());

  -- global levels only: nothing in the schema stores a captain's city.
  select l.id into v_level
    from levels l
   where l.city_id is null
     and l.min_trips <= v_trips
     and l.max_complaints >= v_complaints
   order by l.sort desc limit 1;

  update captain_profiles
     set level_id = coalesce(v_level, level_id),
         trips_count = (select count(*) from trips where captain_id = p_captain and completed_at is not null),
         complaints_count = v_complaints,
         level_renewed_at = now()
   where user_id = p_captain;
  return v_level;
end $$;

-- Accept an offer atomically: exactly one winner, every other offer is rejected,
-- the request is closed and a trip is opened with the captain's commission rate.
create or replace function accept_offer(p_offer_id uuid) returns trips
language plpgsql security definer set search_path = public as $$
declare
  v_offer offers;
  v_request requests;
  v_trip trips;
begin
  select * into v_offer from offers where id = p_offer_id for update;
  if v_offer.id is null then raise exception 'OFFER_NOT_FOUND'; end if;
  if v_offer.status <> 'pending' then raise exception 'OFFER_NOT_PENDING'; end if;

  select * into v_request from requests where id = v_offer.request_id for update;
  if v_request.id is null then raise exception 'REQUEST_NOT_FOUND'; end if;
  if v_request.rider_id <> auth.uid() then raise exception 'NOT_REQUEST_OWNER'; end if;
  if v_request.status not in ('searching', 'offered') then raise exception 'REQUEST_CLOSED'; end if;

  update offers set status = 'accepted' where id = p_offer_id;
  update offers set status = 'rejected'
   where request_id = v_request.id and id <> p_offer_id and status = 'pending';
  update requests set status = 'accepted' where id = v_request.id;

  insert into trips (request_id, captain_id, final_price, commission_rate, distance_km, duration_min)
  values (v_request.id, v_offer.captain_id, v_offer.price,
          commission_rate_for(v_offer.captain_id),
          v_request.distance_km, v_request.duration_min)
  returning * into v_trip;

  insert into notifications (user_id, title, body, payload)
  values (v_offer.captain_id, 'تم قبول عرضك', 'الراكب قبل عرضك، توجّه لنقطة الالتقاء',
          jsonb_build_object('trip_id', v_trip.id, 'type', 'offer_accepted'));
  return v_trip;
end $$;

-- Advance trip state. Allowed transitions are validated here.
create or replace function advance_trip(p_trip_id uuid, p_status trip_status) returns trips
language plpgsql security definer set search_path = public as $$
declare
  v_trip trips;
  v_request requests;
begin
  select * into v_trip from trips where id = p_trip_id for update;
  if v_trip.id is null then raise exception 'TRIP_NOT_FOUND'; end if;
  if v_trip.captain_id <> auth.uid() then raise exception 'NOT_TRIP_CAPTAIN'; end if;

  if p_status = 'arriving' then
    update trips set accepted_at = coalesce(accepted_at, now()) where id = p_trip_id;
  elsif p_status = 'arrived' then
    update trips set arrived_at = now() where id = p_trip_id;
  elsif p_status = 'started' then
    update trips set started_at = now() where id = p_trip_id;
    update requests set status = 'in_progress' where id = v_trip.request_id;
  elsif p_status = 'delivered' then
    update trips set completed_at = now() where id = p_trip_id;
  else
    raise exception 'INVALID_TRANSITION';
  end if;

  select * into v_trip from trips where id = p_trip_id;
  return v_trip;
end $$;

-- Finalise a delivered trip: charge commission from the captain wallet, credit nothing to the rider
-- (cash is collected directly), bump counters, refresh level. Rating stays mandatory client-side.
create or replace function complete_trip(p_trip_id uuid, p_final_price numeric default null)
returns trips language plpgsql security definer set search_path = public as $$
declare
  v_trip trips;
  v_rate numeric;
  v_amount numeric;
  v_wallet wallets;
begin
  select * into v_trip from trips where id = p_trip_id for update;
  if v_trip.id is null then raise exception 'TRIP_NOT_FOUND'; end if;
  if v_trip.captain_id <> auth.uid() and not is_admin() then raise exception 'NOT_ALLOWED'; end if;
  if v_trip.completed_at is null then raise exception 'TRIP_NOT_DELIVERED'; end if;

  v_rate := commission_rate_for(v_trip.captain_id);
  v_amount := round(coalesce(p_final_price, v_trip.final_price, 0) * v_rate / 100.0, 2);

  update trips
     set final_price = coalesce(p_final_price, final_price),
         commission_rate = v_rate,
         commission_amount = v_amount
   where id = p_trip_id
  returning * into v_trip;

  update requests set status = 'completed' where id = v_trip.request_id;

  insert into wallets (user_id, balance) values (v_trip.captain_id, 0)
  on conflict (user_id) do nothing;
  update wallets set balance = balance - v_amount, updated_at = now()
   where user_id = v_trip.captain_id returning * into v_wallet;

  insert into transactions (user_id, trip_id, type, amount, status, note)
  values (v_trip.captain_id, p_trip_id, 'commission', -v_amount, 'completed',
          'عمولة المنصة على الرحلة');

  insert into transactions (user_id, trip_id, type, amount, status, note)
  values (v_trip.captain_id, p_trip_id, 'trip_earning',
          coalesce(v_trip.final_price, 0) - v_amount, 'completed',
          'صافي أرباح الرحلة (تحصيل نقدي)');

  perform refresh_captain_level(v_trip.captain_id);
  return v_trip;
end $$;

-- Cancel a request (rider) with a reason; repeated cancellations create a violation.
create or replace function cancel_request(p_request_id uuid, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_request requests;
  v_recent int;
begin
  select * into v_request from requests where id = p_request_id for update;
  if v_request.id is null then raise exception 'REQUEST_NOT_FOUND'; end if;
  if v_request.rider_id <> auth.uid() then raise exception 'NOT_REQUEST_OWNER'; end if;
  if v_request.status in ('completed', 'cancelled') then return; end if;

  update requests set status = 'cancelled' where id = p_request_id;
  update offers set status = 'rejected' where request_id = p_request_id and status = 'pending';
  update trips set cancel_reason = p_reason where request_id = p_request_id
    and completed_at is null;

  select count(*) into v_recent from requests
   where rider_id = auth.uid() and status = 'cancelled'
     and created_at > now() - interval '7 days';
  if v_recent >= 3 then
    update users set rating = greatest(1, rating - 0.2) where id = auth.uid();
  end if;
end $$;

-- Captain goes online only with approved documents.
create or replace function set_captain_active(p_active boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_active and not my_captain_verified() then
    raise exception 'DOCS_NOT_APPROVED';
  end if;
  insert into captain_profiles (user_id) values (auth.uid())
  on conflict (user_id) do nothing;
  update captain_profiles set active = p_active where user_id = auth.uid();
end $$;

-- Recompute docs_verified after an admin decision.
create or replace function refresh_docs_verified(p_captain uuid) returns boolean
language plpgsql security definer set search_path = public as $$
declare
  v_missing int;
  v_bool boolean;
begin
  select count(*) into v_missing from (
    values ('selfie'), ('national_id'), ('driving_license'), ('vehicle_license'), ('vehicle_photo')
  ) as req(type)
  where not exists (
    select 1 from documents d
     where d.captain_id = p_captain and d.type::text = req.type and d.status = 'approved'
  );
  v_bool := v_missing = 0;
  update captain_profiles set docs_verified = v_bool, active = case when v_bool then active else false end
   where user_id = p_captain;
  return v_bool;
end $$;

-- Admin: review a document.
create or replace function review_document(p_document uuid, p_status doc_status, p_reason text default null)
returns void language plpgsql security definer set search_path = public as $$
declare v_doc documents;
begin
  if not is_admin() then raise exception 'NOT_ADMIN'; end if;
  select * into v_doc from documents where id = p_document for update;
  if v_doc.id is null then raise exception 'DOC_NOT_FOUND'; end if;
  update documents set status = p_status, reject_reason = p_reason,
         reviewed_by = auth.uid(), reviewed_at = now()
   where id = p_document;
  perform refresh_docs_verified(v_doc.captain_id);

  insert into notifications (user_id, title, body, payload)
  values (v_doc.captain_id,
          case when p_status = 'approved' then 'تم اعتماد وثيقتك' else 'تم رفض وثيقتك' end,
          coalesce(p_reason, 'يمكنك الآن استقبال الطلبات'),
          jsonb_build_object('type', 'document_review', 'document_id', p_document));
end $$;

-- Monthly financial report for a captain.
create or replace function monthly_report(p_user uuid, p_month timestamptz default date_trunc('month', now()))
returns table (trips bigint, gross numeric, commission numeric, net numeric)
language sql stable security definer set search_path = public as $$
  select count(*)::bigint,
         coalesce(sum(t.final_price), 0),
         coalesce(sum(t.commission_amount), 0),
         coalesce(sum(t.final_price - t.commission_amount), 0)
  from trips t
  where t.captain_id = p_user
    and t.completed_at >= p_month
    and t.completed_at < p_month + interval '1 month';
$$;

grant execute on function accept_offer(uuid) to authenticated;
grant execute on function advance_trip(uuid, trip_status) to authenticated;
grant execute on function complete_trip(uuid, numeric) to authenticated;
grant execute on function cancel_request(uuid, text) to authenticated;
grant execute on function set_captain_active(boolean) to authenticated;
grant execute on function refresh_captain_level(uuid) to authenticated;
grant execute on function monthly_report(uuid, timestamptz) to authenticated;
grant execute on function review_document(uuid, doc_status, text) to authenticated;
grant execute on function suggest_price(uuid, numeric, numeric) to anon, authenticated;
