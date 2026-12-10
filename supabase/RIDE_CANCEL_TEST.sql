-- RIDE_CANCEL_TEST.sql — cancel before/after captain accept
-- Run in Supabase SQL Editor. Everything inside BEGIN ... ROLLBACK.
begin;

drop table if exists e2e_results;
drop table if exists e2e_ids;

create temp table e2e_results (step text, ok boolean, detail text) on commit drop;
create temp table e2e_ids (rider uuid, captain uuid, service uuid, req uuid, trip uuid) on commit drop;

-- ── fixtures (same pattern) ────────────────────────────────────────────────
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

create function pg_temp.e2e_request(p_rider uuid, p_service uuid) returns uuid
language plpgsql as $$
declare v_id uuid;
begin
  insert into public.requests (rider_id, service_type_id, variant, pickup_lat, pickup_lng, pickup_address,
    drop_lat, drop_lng, drop_address, distance_km, duration_min, suggested_price, rider_price,
    status, payment_method, ride_pin, trip_mode)
  values (p_rider, p_service, null, 30.0444, 31.2357, 'نقطة الالتقاء (E2E)', 30.0626, 31.2497, 'الوجهة (E2E)',
    6.2, 18, 65, 65, 'searching', 'cash', '4821', 'one_way')
  returning id into v_id;
  return v_id;
end $$;

-- ── scenario A: cancel before captain accept ────────────────────────────────
do $$
declare v_rider uuid; v_service uuid; v_req uuid;
begin
  select rider, service into v_rider, v_service from e2e_ids;
  perform pg_temp.e2e_as(v_rider);
  v_req := pg_temp.e2e_request(v_rider, v_service);

  -- cancel before accept
  perform public.cancel_request(v_req, 'E2E: cancelled before accept');
  insert into e2e_results select 'A cancel before accept -> cancelled',
    (select status='cancelled' from public.requests where id=v_req),
    (select status::text from public.requests where id=v_req);

  -- no trip row created
  insert into e2e_results select 'A no trip row created',
    not exists (select 1 from public.trips where request_id=v_req),
    'trips=' || (select count(*)::text from public.trips where request_id=v_req);

  -- no commission/earning ledger
  insert into e2e_results select 'A no ledger entries',
    not exists (select 1 from public.transactions t join public.trips tr on tr.id=t.trip_id where tr.request_id=v_req),
    'ledger rows=0';
exception when others then
  insert into e2e_results values ('A ABORTED', false, sqlerrm);
end $$;

-- ── scenario B: cancel after captain accept ─────────────────────────────────
do $$
declare v_rider uuid; v_captain uuid; v_service uuid; v_req uuid; v_trip uuid; v_before numeric; v_after numeric;
begin
  select rider, captain, service into v_rider, v_captain, v_service from e2e_ids;
  perform pg_temp.e2e_as(v_rider);
  v_req := pg_temp.e2e_request(v_rider, v_service);

  perform pg_temp.e2e_as(v_captain);
  perform public.captain_accept_request(v_req, 65);
  select id into v_trip from public.trips where request_id=v_req;

  -- captain wallet snapshot (no commission yet)
  select balance into v_before from public.wallets where user_id=v_captain;

  -- rider cancels after accept
  perform pg_temp.e2e_as(v_rider);
  perform public.cancel_request(v_req, 'E2E: cancelled after accept');

  insert into e2e_results select 'B cancel after accept -> request cancelled',
    (select status='cancelled' from public.requests where id=v_req),
    (select status::text from public.requests where id=v_req);

  insert into e2e_results select 'B trip cancelled + reason set',
    (select status='cancelled' and cancel_reason is not null from public.trips where id=v_trip),
    (select status::text from public.trips where id=v_trip);

  -- no commission charged (cancel happened before complete) -> wallet unchanged, no ledger
  select balance into v_after from public.wallets where user_id=v_captain;
  insert into e2e_results select 'B no commission charged (wallet unchanged)',
    v_after = v_before and not exists (select 1 from public.transactions where trip_id=v_trip),
    'before=' || coalesce(v_before::text,'null') || ' after=' || coalesce(v_after::text,'null');

  -- cancelling twice is a no-op
  perform public.cancel_request(v_req, 'E2E: second cancel');
  insert into e2e_results values ('B cancelling twice is no-op', true, 'no exception');

  -- cannot advance after cancel
  perform pg_temp.e2e_as(v_captain);
  begin
    perform public.advance_trip(v_trip, 'delivered');
    insert into e2e_results values ('B advance after cancel refused', false, 'no exception raised');
  exception when others then
    insert into e2e_results values ('B advance after cancel refused', sqlerrm like '%TRIP_CANCELLED%', sqlerrm);
  end;
exception when others then
  insert into e2e_results values ('B ABORTED', false, sqlerrm);
end $$;

-- ── verdict ─────────────────────────────────────────────────────────────────
do $$
declare r record; v_total int; v_failed int;
begin
  select count(*), count(*) filter (where not ok) into v_total, v_failed from e2e_results;
  for r in select step, detail from e2e_results where not ok order by step loop
    raise warning 'FAIL % — %', r.step, r.detail;
  end loop;
  raise notice 'RIDE_CANCEL_TEST: % checks, % passed, % failed', v_total, v_total-v_failed, v_failed;
end $$;

select case when ok then 'PASS' else 'FAIL' end as result, step, detail
  from e2e_results
 union all
select case when count(*) filter (where not ok)=0 then 'ALL PASSED' else 'FAILED' end,
       'SUMMARY', 'checks='||count(*)||' passed='||count(*) filter (where ok)||' failed='||count(*) filter (where not ok)
  from e2e_results
 order by 1, 2;

rollback;
