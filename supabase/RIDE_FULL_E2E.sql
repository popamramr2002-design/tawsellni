-- RIDE_FULL_E2E.sql — one full ride lifecycle, intra / private car / cash
-- Run in Supabase SQL Editor. Everything is inside BEGIN ... ROLLBACK.
begin;

drop table if exists e2e_results;
drop table if exists e2e_ids;

create temp table e2e_results (step text, ok boolean, detail text) on commit drop;
create temp table e2e_ids (rider uuid, captain uuid, service uuid, req uuid, trip uuid) on commit drop;

-- ── fixtures ────────────────────────────────────────────────────────────────
do $$
declare v_user uuid; v_service uuid;
begin
  for r in
    select * from (values
      ('rider-e2e@tawsila.local', '+201000000091', 'rider', 'E2E Rider'),
      ('captain-e2e@tawsila.local', '+201000000092', 'captain', 'E2E Captain')
    ) as t(email, phone, role_code, full_name)
  loop
    select id into v_user from auth.users where lower(email)=lower(r.email) limit 1;
    if v_user is null then
      v_user := md5(r.email)::uuid;
      insert into auth.users (instance_id, id, aud, role, email, encrypted_password,
        email_confirmed_at, created_at, updated_at, raw_app_meta_data, raw_user_meta_data,
        confirmation_token, email_change, email_change_token_new, recovery_token,
        email_change_token_current, phone_change, phone_change_token, reauthentication_token)
      values ('00000000-0000-0000-0000-000000000000', v_user, 'authenticated', 'authenticated',
        r.email, '', now(), now(), now(), '{"provider":"email","providers":["email"]}'::jsonb,
        jsonb_build_object('full_name', r.full_name, 'test_user', true), '', '', '', '', '', '', '', '');
    end if;
    insert into auth.identities (provider_id, user_id, identity_data, provider, last_sign_in_at, created_at, updated_at)
    values (v_user::text, v_user, jsonb_build_object('sub', v_user::text, 'email', r.email, 'email_verified', true, 'phone_verified', false),
      'email', now(), now(), now()) on conflict (provider_id, provider) do nothing;
    insert into public.users (id, phone, role, name, status, role_selected)
    values (v_user, r.phone, r.role_code::public.user_role, r.full_name, 'active', true)
    on conflict (id) do update set phone=excluded.phone, role=excluded.role, name=excluded.name, status='active', role_selected=true, updated_at=now();
    insert into public.user_safety_settings (user_id) values (v_user) on conflict (user_id) do nothing;
  end loop;

  insert into public.captain_profiles (user_id, active, docs_verified, experience_years)
  select id, true, true, 3 from auth.users where email='captain-e2e@tawsila.local'
  on conflict (user_id) do update set active=true, docs_verified=true, updated_at=now();

  insert into public.wallets (user_id, balance)
  select id, 500 from auth.users where email in ('rider-e2e@tawsila.local','captain-e2e@tawsila.local')
  on conflict (user_id) do update set balance=500, updated_at=now();

  select id into v_service from public.service_types where scope='inside_city' order by sort_order, code limit 1;
  if v_service is null then
    insert into public.service_types (code, name, icon, base_fare, per_km, per_min, min_fare, scope, variants, sort_order)
    values ('inside_city','داخل المدينة','location_city',12,6.5,1.0,25,'inside_city', array['تروسيكل','ربع نقل','فان'],1)
    returning id into v_service;
  end if;

  insert into e2e_ids (rider, captain, service)
  select (select id from auth.users where email='rider-e2e@tawsila.local'),
         (select id from auth.users where email='captain-e2e@tawsila.local'), v_service;
end $$;

create function pg_temp.e2e_as(p_user uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_user, 'role', 'authenticated')::text, true);
$$;

-- ── scenario ────────────────────────────────────────────────────────────────
do $$
declare
  v_rider uuid; v_captain uuid; v_service uuid; v_req uuid; v_trip uuid; v jsonb; v_status text;
begin
  select rider, captain, service into v_rider, v_captain, v_service from e2e_ids;

  -- 1. rider creates request (intra/private/cash) with notes
  perform pg_temp.e2e_as(v_rider);
  insert into public.requests (rider_id, service_type_id, variant, pickup_lat, pickup_lng, pickup_address,
    drop_lat, drop_lng, drop_address, distance_km, duration_min, suggested_price, rider_price,
    status, payment_method, ride_pin, notes, trip_mode)
  values (v_rider, v_service, null, 30.0444, 31.2357, 'نقطة الالتقاء (E2E)', 30.0626, 31.2497, 'الوجهة (E2E)',
    6.2, 18, 65, 65, 'searching', 'cash', '4821', 'ملاحظة E2E', 'one_way')
  returning id into v_req;
  insert into e2e_ids (req) values (v_req);

  insert into e2e_results select '1 request created searching + notes saved',
    (select status='searching' and notes='ملاحظة E2E' from public.requests where id=v_req),
    (select status::text || ' notes=' || coalesce(notes,'null') from public.requests where id=v_req);

  -- 2. captain accepts
  perform pg_temp.e2e_as(v_captain);
  perform public.captain_accept_request(v_req, 65);
  select id into v_trip from public.trips where request_id=v_req;
  insert into e2e_ids (trip) values (v_trip);
  update e2e_ids set trip=v_trip where rider=v_rider;

  insert into e2e_results select '2 captain accepts -> accepted',
    (select status='accepted' and accepted_at is not null from public.trips where id=v_trip),
    (select status::text from public.trips where id=v_trip);

  -- 3. arriving -> arrived
  perform public.advance_trip(v_trip, 'arriving');
  perform public.advance_trip(v_trip, 'arrived');
  insert into e2e_results select '3 arriving->arrived',
    (select status='arrived' and arrived_at is not null from public.trips where id=v_trip),
    (select status::text from public.trips where id=v_trip);

  -- 4. verify PIN
  v := public.verify_ride_pin(v_trip, '4821');
  insert into e2e_results values ('4 verify_ride_pin ok', coalesce((v->>'ok')::boolean,false), v::text);

  -- 5. started
  perform public.advance_trip(v_trip, 'started');
  insert into e2e_results select '5 started + request in_progress',
    (select status='started' and started_at is not null from public.trips where id=v_trip)
      and (select status='in_progress' from public.requests where id=v_req),
    (select status::text from public.trips where id=v_trip);

  -- 6. backdate started_at 3 min
  update public.trips set started_at = now() - interval '3 minutes' where id=v_trip;
  insert into e2e_results select '6 started_at backdated 3min', true, 'ok';

  -- 7. delivered
  perform public.advance_trip(v_trip, 'delivered');
  insert into e2e_results select '7 delivered',
    (select status='delivered' and completed_at is not null from public.trips where id=v_trip),
    (select status::text from public.trips where id=v_trip);

  -- 8. complete_trip (captain)
  perform public.complete_trip(v_trip, 65);
  insert into e2e_results select '8 complete_trip -> completed',
    (select status='completed' from public.trips where id=v_trip)
      and (select status='completed' from public.requests where id=v_req),
    (select status::text from public.trips where id=v_trip);

  -- 9. rider_confirm_delivery (idempotent follow-up)
  perform pg_temp.e2e_as(v_rider);
  perform public.rider_confirm_delivery(v_trip);
  insert into e2e_results select '9 rider_confirm_delivery keeps completed',
    (select status='completed' from public.trips where id=v_trip),
    (select status::text from public.trips where id=v_trip);

  -- 10. final: status=completed + notes saved
  insert into e2e_results select '10 FINAL status=completed & notes saved',
    (select status='completed' from public.trips where id=v_trip)
      and (select notes='ملاحظة E2E' from public.requests where id=v_req),
    (select 'trip=' || t.status::text || ' req=' || r.status::text || ' notes=' || coalesce(r.notes,'null')
       from public.trips t join public.requests r on r.id=t.request_id where t.id=v_trip);
exception when others then
  insert into e2e_results values ('ABORTED', false, sqlerrm);
end $$;

-- ── verdict ─────────────────────────────────────────────────────────────────
do $$
declare r record; v_total int; v_failed int;
begin
  select count(*), count(*) filter (where not ok) into v_total, v_failed from e2e_results;
  for r in select step, detail from e2e_results where not ok order by step loop
    raise warning 'FAIL % — %', r.step, r.detail;
  end loop;
  raise notice 'RIDE_FULL_E2E: % checks, % passed, % failed', v_total, v_total-v_failed, v_failed;
end $$;

select case when ok then 'PASS' else 'FAIL' end as result, step, detail
  from e2e_results
 union all
select case when count(*) filter (where not ok)=0 then 'ALL PASSED' else 'FAILED' end,
       'SUMMARY', 'checks='||count(*)||' passed='||count(*) filter (where ok)||' failed='||count(*) filter (where not ok)
  from e2e_results
 order by 1, 2;

rollback;
