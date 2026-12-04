-- ═══════════════════════════════════════════════════════════════════════════
-- RIDE_EDGE_CASES_TEST.sql — edge cases (PHASE 1.5)
-- ═══════════════════════════════════════════════════════════════════════════
begin;

drop table if exists e2e_results;
drop table if exists e2e_ids;
create temp table e2e_results (step text, ok boolean, detail text) on commit drop;
create temp table e2e_ids (rider uuid, captain uuid, service uuid) on commit drop;

do $$
declare v_user_id uuid; v_service uuid; r record;
begin
  for r in
    select * from (values
      ('rider-ec@tawsila.local','+201000000095','rider','EC Rider'),
      ('captain-ec@tawsila.local','+201000000096','captain','EC Captain')
    ) as t(email,phone,role_code,full_name)
  loop
    select u.id into v_user_id from auth.users u where lower(u.email)=lower(r.email) limit 1;
    if v_user_id is null then
      v_user_id := md5(r.email)::uuid;
      insert into auth.users (instance_id,id,aud,role,email,encrypted_password,email_confirmed_at,created_at,updated_at,raw_app_meta_data,raw_user_meta_data,confirmation_token,email_change,email_change_token_new,recovery_token,email_change_token_current,phone_change,phone_change_token,reauthentication_token)
      values ('00000000-0000-0000-0000-000000000000',v_user_id,'authenticated','authenticated',r.email,'',now(),now(),now(),'{"provider":"email","providers":["email"]}'::jsonb,jsonb_build_object('full_name',r.full_name,'test_user',true),'','','','','','','','');
    end if;
    insert into auth.identities (provider_id,user_id,identity_data,provider,last_sign_in_at,created_at,updated_at)
    values (v_user_id::text,v_user_id,jsonb_build_object('sub',v_user_id::text,'email',r.email,'email_verified',true,'phone_verified',false),'email',now(),now(),now())
    on conflict (provider_id,provider) do nothing;
    insert into public.users (id,phone,role,name,status,role_selected)
    values (v_user_id,r.phone,r.role_code::public.user_role,r.full_name,'active',true)
    on conflict (id) do update set phone=excluded.phone,role=excluded.role,name=excluded.name,status='active',role_selected=true,updated_at=now();
    insert into public.user_safety_settings (user_id) values (v_user_id) on conflict (user_id) do nothing;
  end loop;
  insert into public.captain_profiles (user_id,active,docs_verified,experience_years)
  select u.id,true,true,3 from auth.users u where u.email='captain-ec@tawsila.local'
  on conflict (user_id) do update set active=true,docs_verified=true,updated_at=now();
  insert into public.wallets (user_id,balance) select u.id,500 from auth.users u where u.email in ('rider-ec@tawsila.local','captain-ec@tawsila.local') on conflict (user_id) do update set balance=500,updated_at=now();
  select id into v_service from public.service_types where scope='inside_city' order by sort_order,code limit 1;
  if v_service is null then
    insert into public.service_types (code,name,icon,base_fare,per_km,per_min,min_fare,scope,variants,sort_order) values ('inside_city','داخل المدينة','location_city',12,6.5,1.0,25,'inside_city',array['تروسيكل','ربع نقل','فان'],1) returning id into v_service;
  end if;
  insert into e2e_ids (rider,captain,service) values (
    (select id from auth.users where email='rider-ec@tawsila.local'),
    (select id from auth.users where email='captain-ec@tawsila.local'), v_service);
end $$;

create function pg_temp.e2e_as(p_user uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub',p_user,'role','authenticated')::text, true);
$$;

create function pg_temp.e2e_request(p_rider uuid, p_service uuid, p_variant text, p_payment text, p_price numeric, p_pin text) returns uuid
language plpgsql as $$
declare v_id uuid; begin
  insert into public.requests (rider_id,service_type_id,variant,pickup_lat,pickup_lng,pickup_address,drop_lat,drop_lng,drop_address,distance_km,duration_min,suggested_price,rider_price,status,payment_method,ride_pin)
  values (p_rider,p_service,p_variant,30.0444,31.2357,'EC pickup',30.0626,31.2497,'EC drop',6.2,18,p_price,p_price,'searching',p_payment,p_pin)
  returning id into v_id;
  return v_id;
end $$;

-- EC.01: 3 wrong PINs lock for 60s, correct PIN refused during lockout
do $$
declare v_rider uuid; v_captain uuid; v_service uuid; v_req uuid; v_trip uuid; v jsonb;
begin
  begin
  select rider,captain,service into v_rider,v_captain,v_service from e2e_ids;
  perform pg_temp.e2e_as(v_rider);
  v_req := pg_temp.e2e_request(v_rider,v_service,null,'cash',30,'4821');
  perform pg_temp.e2e_as(v_captain);
  perform public.captain_accept_request(v_req,30);
  select id into v_trip from public.trips where request_id=v_req;
  perform public.advance_trip(v_trip,'arrived');
  perform public.verify_ride_pin(v_trip,'0000');
  perform public.verify_ride_pin(v_trip,'0000');
  v := public.verify_ride_pin(v_trip,'0000');
  insert into e2e_results values ('EC.01 three wrong PINs → locked 60s', v->>'code'='locked' and (v->>'retry_after')::int between 1 and 60, v::text);
  v := public.verify_ride_pin(v_trip,'4821');
  insert into e2e_results values ('EC.02 correct PIN during lockout refused', v->>'code'='locked', v::text);
  -- cleanup
  perform pg_temp.e2e_as(v_rider);
  perform public.cancel_request(v_req,'cleanup');
  exception when others then insert into e2e_results values ('EC.01/02 ABORTED',false,sqlerrm);
  end;
end $$;

-- EC.03: lockout expiry allows correct PIN
do $$
declare v_rider uuid; v_captain uuid; v_service uuid; v_req uuid; v_trip uuid; v jsonb;
begin
  begin
  select rider,captain,service into v_rider,v_captain,v_service from e2e_ids;
  perform pg_temp.e2e_as(v_rider);
  v_req := pg_temp.e2e_request(v_rider,v_service,null,'cash',30,'4821');
  perform pg_temp.e2e_as(v_captain);
  perform public.captain_accept_request(v_req,30);
  select id into v_trip from public.trips where request_id=v_req;
  perform public.advance_trip(v_trip,'arrived');
  perform public.verify_ride_pin(v_trip,'0000');
  perform public.verify_ride_pin(v_trip,'0000');
  perform public.verify_ride_pin(v_trip,'0000');
  update public.requests set ride_pin_locked_until=now()-interval '1 second' where id=v_req;
  v := public.verify_ride_pin(v_trip,'4821');
  insert into e2e_results values ('EC.03 PIN accepted after lockout expiry', coalesce((v->>'ok')::boolean,false), v::text);
  perform pg_temp.e2e_as(v_rider);
  perform public.cancel_request(v_req,'cleanup');
  exception when others then insert into e2e_results values ('EC.03 ABORTED',false,sqlerrm);
  end;
end $$;

-- EC.04: start without PIN → PIN_NOT_VERIFIED
do $$
declare v_rider uuid; v_captain uuid; v_service uuid; v_req uuid; v_trip uuid; v_err text;
begin
  begin
  select rider,captain,service into v_rider,v_captain,v_service from e2e_ids;
  perform pg_temp.e2e_as(v_rider);
  v_req := pg_temp.e2e_request(v_rider,v_service,null,'cash',30,'4821');
  perform pg_temp.e2e_as(v_captain);
  perform public.captain_accept_request(v_req,30);
  select id into v_trip from public.trips where request_id=v_req;
  perform public.advance_trip(v_trip,'arrived');
  begin
    perform public.advance_trip(v_trip,'started');
    insert into e2e_results values ('EC.04 start without PIN refused',false,'no exception');
  exception when others then
    v_err := sqlerrm;
    insert into e2e_results values ('EC.04 start without PIN refused', v_err like '%PIN_NOT_VERIFIED%', v_err);
  end;
  perform pg_temp.e2e_as(v_rider);
  perform public.cancel_request(v_req,'cleanup');
  exception when others then insert into e2e_results values ('EC.04 ABORTED',false,sqlerrm);
  end;
end $$;

-- EC.05: delivered before 2 min → TOO_EARLY_TO_COMPLETE
do $$
declare v_rider uuid; v_captain uuid; v_service uuid; v_req uuid; v_trip uuid; v_err text;
begin
  begin
  select rider,captain,service into v_rider,v_captain,v_service from e2e_ids;
  perform pg_temp.e2e_as(v_rider);
  v_req := pg_temp.e2e_request(v_rider,v_service,null,'cash',30,'4821');
  perform pg_temp.e2e_as(v_captain);
  perform public.captain_accept_request(v_req,30);
  select id into v_trip from public.trips where request_id=v_req;
  perform public.advance_trip(v_trip,'arriving');
  perform public.advance_trip(v_trip,'arrived');
  perform public.verify_ride_pin(v_trip,'4821');
  perform public.advance_trip(v_trip,'started');
  begin
    perform public.advance_trip(v_trip,'delivered');
    insert into e2e_results values ('EC.05 delivered before 2min refused',false,'no exception');
  exception when others then
    v_err := sqlerrm;
    insert into e2e_results values ('EC.05 delivered before 2min refused', v_err like '%TOO_EARLY_TO_COMPLETE%', v_err);
  end;
  perform pg_temp.e2e_as(v_rider);
  perform public.cancel_request(v_req,'cleanup');
  exception when others then insert into e2e_results values ('EC.05 ABORTED',false,sqlerrm);
  end;
end $$;

-- EC.06: complete unstarted → TRIP_NOT_STARTED
do $$
declare v_rider uuid; v_captain uuid; v_service uuid; v_req uuid; v_trip uuid; v_err text;
begin
  begin
  select rider,captain,service into v_rider,v_captain,v_service from e2e_ids;
  perform pg_temp.e2e_as(v_rider);
  v_req := pg_temp.e2e_request(v_rider,v_service,null,'cash',30,'4821');
  perform pg_temp.e2e_as(v_captain);
  perform public.captain_accept_request(v_req,30);
  select id into v_trip from public.trips where request_id=v_req;
  perform public.advance_trip(v_trip,'arrived');
  begin
    perform public.complete_trip(v_trip,30);
    insert into e2e_results values ('EC.06 complete unstarted refused',false,'no exception');
  exception when others then
    v_err := sqlerrm;
    insert into e2e_results values ('EC.06 complete unstarted refused', v_err like '%TRIP_NOT_STARTED%', v_err);
  end;
  perform pg_temp.e2e_as(v_rider);
  perform public.cancel_request(v_req,'cleanup');
  exception when others then insert into e2e_results values ('EC.06 ABORTED',false,sqlerrm);
  end;
end $$;

-- EC.07: complete undelivered (started but not delivered) → TRIP_NOT_DELIVERED
do $$
declare v_rider uuid; v_captain uuid; v_service uuid; v_req uuid; v_trip uuid; v_err text;
begin
  begin
  select rider,captain,service into v_rider,v_captain,v_service from e2e_ids;
  perform pg_temp.e2e_as(v_rider);
  v_req := pg_temp.e2e_request(v_rider,v_service,null,'cash',30,'4821');
  perform pg_temp.e2e_as(v_captain);
  perform public.captain_accept_request(v_req,30);
  select id into v_trip from public.trips where request_id=v_req;
  perform public.advance_trip(v_trip,'arriving');
  perform public.advance_trip(v_trip,'arrived');
  perform public.verify_ride_pin(v_trip,'4821');
  perform public.advance_trip(v_trip,'started');
  begin
    perform public.complete_trip(v_trip,30);
    insert into e2e_results values ('EC.07 complete undelivered refused',false,'no exception');
  exception when others then
    v_err := sqlerrm;
    insert into e2e_results values ('EC.07 complete undelivered refused', v_err like '%TRIP_NOT_DELIVERED%', v_err);
  end;
  perform pg_temp.e2e_as(v_rider);
  perform public.cancel_request(v_req,'cleanup');
  exception when others then insert into e2e_results values ('EC.07 ABORTED',false,sqlerrm);
  end;
end $$;

-- EC.08: idempotent complete (retry) no double charge
do $$
declare v_rider uuid; v_captain uuid; v_service uuid; v_req uuid; v_trip uuid;
  v_comm1 int; v_comm2 int; v_price numeric := 40;
begin
  begin
  select rider,captain,service into v_rider,v_captain,v_service from e2e_ids;
  perform pg_temp.e2e_as(v_rider);
  v_req := pg_temp.e2e_request(v_rider,v_service,null,'cash',v_price,'4821');
  perform pg_temp.e2e_as(v_captain);
  perform public.captain_accept_request(v_req,v_price);
  select id into v_trip from public.trips where request_id=v_req;
  perform public.advance_trip(v_trip,'arriving');
  perform public.advance_trip(v_trip,'arrived');
  perform public.verify_ride_pin(v_trip,'4821');
  perform public.advance_trip(v_trip,'started');
  update public.trips set started_at=now()-interval '2 minutes 5 seconds' where id=v_trip;
  perform public.advance_trip(v_trip,'delivered');
  perform public.complete_trip(v_trip,v_price);
  select count(*) into v_comm1 from public.transactions where trip_id=v_trip and type='commission';
  perform public.complete_trip(v_trip,v_price);
  select count(*) into v_comm2 from public.transactions where trip_id=v_trip and type='commission';
  insert into e2e_results values ('EC.08 idempotent complete no double charge', v_comm1=1 and v_comm2=1, 'before='||v_comm1||' after='||v_comm2);
  exception when others then insert into e2e_results values ('EC.08 ABORTED',false,sqlerrm);
  end;
end $$;

-- EC.09: rider confirm by non-owner → NOT_REQUEST_OWNER
do $$
declare v_rider uuid; v_captain uuid; v_service uuid; v_req uuid; v_trip uuid; v_err text;
begin
  begin
  select rider,captain,service into v_rider,v_captain,v_service from e2e_ids;
  perform pg_temp.e2e_as(v_rider);
  v_req := pg_temp.e2e_request(v_rider,v_service,null,'cash',30,'4821');
  perform pg_temp.e2e_as(v_captain);
  perform public.captain_accept_request(v_req,30);
  select id into v_trip from public.trips where request_id=v_req;
  perform public.advance_trip(v_trip,'arriving');
  perform public.advance_trip(v_trip,'arrived');
  perform public.verify_ride_pin(v_trip,'4821');
  perform public.advance_trip(v_trip,'started');
  -- captain tries to rider-confirm
  begin
    perform public.rider_confirm_delivery(v_trip);
    insert into e2e_results values ('EC.09 rider-confirm by non-owner refused',false,'no exception');
  exception when others then
    v_err := sqlerrm;
    insert into e2e_results values ('EC.09 rider-confirm by non-owner refused', v_err like '%NOT_REQUEST_OWNER%', v_err);
  end;
  perform pg_temp.e2e_as(v_rider);
  perform public.cancel_request(v_req,'cleanup');
  exception when others then insert into e2e_results values ('EC.09 ABORTED',false,sqlerrm);
  end;
end $$;

-- EC.10: cancel twice is no-op
do $$
declare v_rider uuid; v_captain uuid; v_service uuid; v_req uuid; v_trip uuid;
begin
  begin
  select rider,captain,service into v_rider,v_captain,v_service from e2e_ids;
  perform pg_temp.e2e_as(v_rider);
  v_req := pg_temp.e2e_request(v_rider,v_service,null,'cash',30,'4821');
  perform pg_temp.e2e_as(v_captain);
  perform public.captain_accept_request(v_req,30);
  select id into v_trip from public.trips where request_id=v_req;
  perform pg_temp.e2e_as(v_rider);
  perform public.cancel_request(v_req,'first');
  begin
    perform public.cancel_request(v_req,'second');
    insert into e2e_results values ('EC.10 cancel twice no-op',true,'no exception');
  exception when others then
    insert into e2e_results values ('EC.10 cancel twice no-op',false,sqlerrm);
  end;
  exception when others then insert into e2e_results values ('EC.10 ABORTED',false,sqlerrm);
  end;
end $$;

-- EC.11: advance after cancelled → TRIP_CANCELLED
do $$
declare v_rider uuid; v_captain uuid; v_service uuid; v_req uuid; v_trip uuid; v_err text;
begin
  begin
  select rider,captain,service into v_rider,v_captain,v_service from e2e_ids;
  perform pg_temp.e2e_as(v_rider);
  v_req := pg_temp.e2e_request(v_rider,v_service,null,'cash',30,'4821');
  perform pg_temp.e2e_as(v_captain);
  perform public.captain_accept_request(v_req,30);
  select id into v_trip from public.trips where request_id=v_req;
  perform pg_temp.e2e_as(v_rider);
  perform public.cancel_request(v_req,'cancel');
  perform pg_temp.e2e_as(v_captain);
  begin
    perform public.advance_trip(v_trip,'delivered');
    insert into e2e_results values ('EC.11 advance after cancelled refused',false,'no exception');
  exception when others then
    v_err := sqlerrm;
    insert into e2e_results values ('EC.11 advance after cancelled refused', v_err like '%TRIP_CANCELLED%', v_err);
  end;
  exception when others then insert into e2e_results values ('EC.11 ABORTED',false,sqlerrm);
  end;
end $$;

-- EC.12: one captain cannot hold two live rides (unique index)
do $$
declare v_rider uuid; v_captain uuid; v_service uuid; v_req1 uuid; v_req2 uuid; v_err text;
begin
  begin
  select rider,captain,service into v_rider,v_captain,v_service from e2e_ids;
  perform pg_temp.e2e_as(v_rider);
  v_req1 := pg_temp.e2e_request(v_rider,v_service,null,'cash',30,'4821');
  perform pg_temp.e2e_as(v_captain);
  perform public.captain_accept_request(v_req1,30);
  -- second request accepted by same captain should violate unique index
  perform pg_temp.e2e_as(v_rider);
  v_req2 := pg_temp.e2e_request(v_rider,v_service,null,'cash',30,'4821');
  perform pg_temp.e2e_as(v_captain);
  begin
    perform public.captain_accept_request(v_req2,30);
    insert into e2e_results values ('EC.12 one-live-ride enforced',false,'no exception raised');
  exception when others then
    v_err := sqlerrm;
    insert into e2e_results values ('EC.12 one-live-ride enforced', v_err like '%unique%' or v_err like '%duplicate%', v_err);
  end;
  -- cleanup
  perform pg_temp.e2e_as(v_rider);
  perform public.cancel_request(v_req1,'cleanup');
  exception when others then insert into e2e_results values ('EC.12 ABORTED',false,sqlerrm);
  end;
end $$;

-- verdict
do $$
declare r record; v_total int; v_failed int;
begin
  select count(*), count(*) filter (where not ok) into v_total, v_failed from e2e_results;
  for r in select step,detail from e2e_results where not ok order by step loop
    raise warning 'FAIL % — %', r.step, r.detail;
  end loop;
  raise notice 'RIDE_EDGE_CASES_TEST: % checks, % passed, % failed', v_total, v_total-v_failed, v_failed;
end $$;

select result, step, detail from (
  select case when ok then 1 else 0 end as ord,
         case when ok then 'PASS' else 'FAIL' end as result,
         step, detail from e2e_results
  union all
  select 2, case when count(*) filter (where not ok)=0 then 'ALL PASSED' else 'FAILED' end,
         'SUMMARY', 'checks='||count(*)||' passed='||count(*) filter (where ok)||' failed='||count(*) filter (where not ok)
  from e2e_results
) t order by ord, step;
rollback;
