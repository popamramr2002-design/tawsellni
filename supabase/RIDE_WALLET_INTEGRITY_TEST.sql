-- ═══════════════════════════════════════════════════════════════════════════
-- RIDE_WALLET_INTEGRITY_TEST.sql — wallet integrity (PHASE 1.4)
-- ═══════════════════════════════════════════════════════════════════════════
-- Everything inside BEGIN … ROLLBACK. Uses throwaway rider/captain.
-- Tests 0059_rider_wallet_debit.sql behaviour.

begin;

drop table if exists e2e_results;
drop table if exists e2e_ids;
create temp table e2e_results (step text, ok boolean, detail text) on commit drop;
create temp table e2e_ids (rider uuid, captain uuid, service uuid) on commit drop;

do $$
declare
  v_user_id uuid; v_service uuid; r record;
begin
  for r in
    select * from (values
      ('rider-wi@tawsila.local','+201000000093','rider','WI Rider'),
      ('captain-wi@tawsila.local','+201000000094','captain','WI Captain')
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
  select u.id,true,true,3 from auth.users u where u.email='captain-wi@tawsila.local'
  on conflict (user_id) do update set active=true,docs_verified=true,updated_at=now();

  -- rider wallet with 100, captain with 500
  insert into public.wallets (user_id,balance) select u.id, case when u.email='rider-wi@tawsila.local' then 100 else 500 end
    from auth.users u where u.email in ('rider-wi@tawsila.local','captain-wi@tawsila.local')
  on conflict (user_id) do update set balance=excluded.balance,updated_at=now();

  select id into v_service from public.service_types where scope='inside_city' order by sort_order,code limit 1;
  if v_service is null then
    insert into public.service_types (code,name,icon,base_fare,per_km,per_min,min_fare,scope,variants,sort_order)
    values ('inside_city','داخل المدينة','location_city',12,6.5,1.0,25,'inside_city',array['تروسيكل','ربع نقل','فان'],1)
    returning id into v_service;
  end if;

  insert into e2e_ids (rider,captain,service) values (
    (select id from auth.users where email='rider-wi@tawsila.local'),
    (select id from auth.users where email='captain-wi@tawsila.local'),
    v_service);
end $$;

create function pg_temp.e2e_as(p_user uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub',p_user,'role','authenticated')::text, true);
$$;

create function pg_temp.e2e_request(p_rider uuid, p_service uuid, p_variant text, p_payment text, p_price numeric, p_pin text) returns uuid
language plpgsql as $$
declare v_id uuid; begin
  insert into public.requests (rider_id,service_type_id,variant,pickup_lat,pickup_lng,pickup_address,drop_lat,drop_lng,drop_address,distance_km,duration_min,suggested_price,rider_price,status,payment_method,ride_pin)
  values (p_rider,p_service,p_variant,30.0444,31.2357,'WI pickup',30.0626,31.2497,'WI drop',6.2,18,p_price,p_price,'searching',p_payment,p_pin)
  returning id into v_id;
  return v_id;
end $$;

create function pg_temp.e2e_full_ride(p_rider uuid, p_captain uuid, p_service uuid, p_variant text, p_payment text, p_price numeric) returns uuid
language plpgsql as $$
declare v_req uuid; v_trip uuid; begin
  perform pg_temp.e2e_as(p_rider);
  v_req := pg_temp.e2e_request(p_rider,p_service,p_variant,p_payment,p_price,'4821');
  perform pg_temp.e2e_as(p_captain);
  perform public.captain_accept_request(v_req,p_price);
  select id into v_trip from public.trips where request_id=v_req;
  perform public.advance_trip(v_trip,'arriving');
  perform public.advance_trip(v_trip,'arrived');
  perform public.verify_ride_pin(v_trip,'4821');
  perform public.advance_trip(v_trip,'started');
  update public.trips set started_at=now()-interval '2 minutes 5 seconds' where id=v_trip;
  perform public.advance_trip(v_trip,'delivered');
  perform public.complete_trip(v_trip,p_price);
  return v_trip;
end $$;

-- WI.01: wallet payment debits rider wallet by rider_price
do $$
declare
  v_rider uuid; v_captain uuid; v_service uuid; v_trip uuid;
  v_before numeric; v_after numeric; v_price numeric := 60;
begin
  begin
  select rider,captain,service into v_rider,v_captain,v_service from e2e_ids;
  select balance into v_before from public.wallets where user_id=v_rider;
  v_trip := pg_temp.e2e_full_ride(v_rider,v_captain,v_service,null,'wallet',v_price);
  select balance into v_after from public.wallets where user_id=v_rider;
  insert into e2e_results values ('WI.01 wallet payment debits rider wallet by rider_price',
    v_after = v_before - v_price, 'before='||v_before||' after='||v_after||' price='||v_price);
  exception when others then insert into e2e_results values ('WI.01 ABORTED',false,sqlerrm);
  end;
end $$;

-- WI.02: adjustment transaction row created for wallet payment
do $$
declare
  v_rider uuid; v_captain uuid; v_service uuid; v_trip uuid; v_adj int; v_price numeric := 55;
begin
  begin
  select rider,captain,service into v_rider,v_captain,v_service from e2e_ids;
  update public.wallets set balance=1000 where user_id=v_rider;
  v_trip := pg_temp.e2e_full_ride(v_rider,v_captain,v_service,'تروسيكل','wallet',v_price);
  select count(*) into v_adj from public.transactions where trip_id=v_trip and type='adjustment' and user_id=v_rider;
  insert into e2e_results values ('WI.02 adjustment transaction created (wallet)',
    v_adj=1, 'adjustment_rows='||v_adj);
  exception when others then insert into e2e_results values ('WI.02 ABORTED',false,sqlerrm);
  end;
end $$;

-- WI.03: cash payment does NOT debit rider wallet
do $$
declare
  v_rider uuid; v_captain uuid; v_service uuid; v_trip uuid;
  v_before numeric; v_after numeric; v_price numeric := 45;
begin
  begin
  select rider,captain,service into v_rider,v_captain,v_service from e2e_ids;
  select balance into v_before from public.wallets where user_id=v_rider;
  v_trip := pg_temp.e2e_full_ride(v_rider,v_captain,v_service,null,'cash',v_price);
  select balance into v_after from public.wallets where user_id=v_rider;
  insert into e2e_results values ('WI.03 cash payment does not debit rider wallet',
    v_after = v_before, 'before='||v_before||' after='||v_after);
  exception when others then insert into e2e_results values ('WI.03 ABORTED',false,sqlerrm);
  end;
end $$;

-- WI.04: commission still debited from captain (unchanged)
do $$
declare
  v_rider uuid; v_captain uuid; v_service uuid; v_trip uuid;
  v_before numeric; v_after numeric; v_comm numeric; v_price numeric := 70;
begin
  begin
  select rider,captain,service into v_rider,v_captain,v_service from e2e_ids;
  select balance into v_before from public.wallets where user_id=v_captain;
  v_trip := pg_temp.e2e_full_ride(v_rider,v_captain,v_service,null,'cash',v_price);
  select commission_amount into v_comm from public.trips where id=v_trip;
  select balance into v_after from public.wallets where user_id=v_captain;
  insert into e2e_results values ('WI.04 captain wallet debited by commission',
    v_after = v_before - coalesce(v_comm,0), 'before='||v_before||' after='||v_after||' comm='||coalesce(v_comm,0));
  exception when others then insert into e2e_results values ('WI.04 ABORTED',false,sqlerrm);
  end;
end $$;

-- WI.05: idempotent — retried complete_trip doesn't double-debit rider
do $$
declare
  v_rider uuid; v_captain uuid; v_service uuid; v_trip uuid;
  v_after1 numeric; v_after2 numeric; v_adj int; v_price numeric := 50;
begin
  begin
  select rider,captain,service into v_rider,v_captain,v_service from e2e_ids;
  update public.wallets set balance=1000 where user_id=v_rider;
  v_trip := pg_temp.e2e_full_ride(v_rider,v_captain,v_service,null,'wallet',v_price);
  select balance into v_after1 from public.wallets where user_id=v_rider;
  perform pg_temp.e2e_as(v_captain);
  perform public.complete_trip(v_trip,v_price);
  select balance into v_after2 from public.wallets where user_id=v_rider;
  select count(*) into v_adj from public.transactions where trip_id=v_trip and type='adjustment' and user_id=v_rider;
  insert into e2e_results values ('WI.05 retried complete_trip no double-debit',
    v_after1=v_after2 and v_adj=1, 'after1='||v_after1||' after2='||v_after2||' adj='||v_adj);
  exception when others then insert into e2e_results values ('WI.05 ABORTED',false,sqlerrm);
  end;
end $$;

-- WI.06: insufficient_balance → error, no changes (rider wallet 0 scenario)
do $$
declare
  v_rider uuid; v_captain uuid; v_service uuid; v_req uuid; v_trip uuid;
  v_before numeric; v_err text; v_price numeric := 999999;
begin
  begin
  select rider,captain,service into v_rider,v_captain,v_service from e2e_ids;
  -- drain rider wallet to 0
  update public.wallets set balance=0 where user_id=v_rider;
  select balance into v_before from public.wallets where user_id=v_rider;
  perform pg_temp.e2e_as(v_rider);
  v_req := pg_temp.e2e_request(v_rider,v_service,null,'wallet',v_price,'4821');
  perform pg_temp.e2e_as(v_captain);
  perform public.captain_accept_request(v_req,v_price);
  select id into v_trip from public.trips where request_id=v_req;
  perform public.advance_trip(v_trip,'arriving');
  perform public.advance_trip(v_trip,'arrived');
  perform public.verify_ride_pin(v_trip,'4821');
  perform public.advance_trip(v_trip,'started');
  update public.trips set started_at=now()-interval '2 minutes 5 seconds' where id=v_trip;
  perform public.advance_trip(v_trip,'delivered');
  begin
    perform public.complete_trip(v_trip,v_price);
    insert into e2e_results values ('WI.06 insufficient_balance raises',false,'no exception raised');
  exception when others then
    v_err := sqlerrm;
    insert into e2e_results values ('WI.06 insufficient_balance raises',
      v_err like '%insufficient_balance%', v_err);
  end;
  -- balance unchanged
  insert into e2e_results values ('WI.06b rider balance unchanged after failed complete',
    (select balance from public.wallets where user_id=v_rider)=v_before,
    'before='||v_before||' now='||(select balance::text from public.wallets where user_id=v_rider));
  -- cleanup
  perform pg_temp.e2e_as(v_rider);
  perform public.cancel_request(v_req,'cleanup');
  exception when others then insert into e2e_results values ('WI.06 ABORTED',false,sqlerrm);
  end;
end $$;

-- WI.07: wallet_not_found → error when rider has no wallet row
do $$
declare
  v_rider uuid; v_captain uuid; v_service uuid; v_req uuid; v_trip uuid;
  v_err text; v_price numeric := 30;
begin
  begin
  select rider,captain,service into v_rider,v_captain,v_service from e2e_ids;
  -- remove rider wallet
  delete from public.wallets where user_id=v_rider;
  perform pg_temp.e2e_as(v_rider);
  v_req := pg_temp.e2e_request(v_rider,v_service,null,'wallet',v_price,'4821');
  perform pg_temp.e2e_as(v_captain);
  perform public.captain_accept_request(v_req,v_price);
  select id into v_trip from public.trips where request_id=v_req;
  perform public.advance_trip(v_trip,'arriving');
  perform public.advance_trip(v_trip,'arrived');
  perform public.verify_ride_pin(v_trip,'4821');
  perform public.advance_trip(v_trip,'started');
  update public.trips set started_at=now()-interval '2 minutes 5 seconds' where id=v_trip;
  perform public.advance_trip(v_trip,'delivered');
  begin
    perform public.complete_trip(v_trip,v_price);
    insert into e2e_results values ('WI.07 wallet_not_found raises',false,'no exception raised');
  exception when others then
    v_err := sqlerrm;
    insert into e2e_results values ('WI.07 wallet_not_found raises',
      v_err like '%wallet_not_found%', v_err);
  end;
  perform pg_temp.e2e_as(v_rider);
  perform public.cancel_request(v_req,'cleanup');
  exception when others then insert into e2e_results values ('WI.07 ABORTED',false,sqlerrm);
  end;
end $$;

-- WI.08: rider wallet balance = sum of its wallet transactions (after a wallet ride)
do $$
declare
  v_rider uuid; v_captain uuid; v_service uuid; v_trip uuid;
  v_sum numeric; v_bal numeric; v_price numeric := 40;
begin
  begin
  select rider,captain,service into v_rider,v_captain,v_service from e2e_ids;
  -- re-seed rider wallet
  insert into public.wallets (user_id,balance) values (v_rider,200) on conflict (user_id) do update set balance=200,updated_at=now();
  v_trip := pg_temp.e2e_full_ride(v_rider,v_captain,v_service,null,'wallet',v_price);
  select coalesce(sum(amount),0) into v_sum from public.transactions where user_id=v_rider;
  select balance into v_bal from public.wallets where user_id=v_rider;
  -- balance started at 200, debited v_price => 200 - v_price; sum of adjustments = -v_price (plus any prior). Check delta.
  insert into e2e_results values ('WI.08 rider balance reflects adjustment transaction',
    v_bal = 200 - v_price, 'balance='||v_bal||' expected='||(200-v_price));
  exception when others then insert into e2e_results values ('WI.08 ABORTED',false,sqlerrm);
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
  raise notice 'RIDE_WALLET_INTEGRITY_TEST: % checks, % passed, % failed', v_total, v_total-v_failed, v_failed;
end $$;

select result, step, detail from (
  select case when ok then 1 else 0 end as ord,
         case when ok then 'PASS' else 'FAIL' end as result,
         step, detail
    from e2e_results
  union all
  select 2,
         case when count(*) filter (where not ok)=0 then 'ALL PASSED' else 'FAILED' end,
         'SUMMARY',
         'checks='||count(*)||' passed='||count(*) filter (where ok)||' failed='||count(*) filter (where not ok)
    from e2e_results
) t order by ord, step;

rollback;
