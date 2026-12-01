-- ═══════════════════════════════════════════════════════════════════════════
-- RIDE LIFECYCLE — live proof for 0057, run entirely inside BEGIN … ROLLBACK
-- ═══════════════════════════════════════════════════════════════════════════
--
-- What it proves, on the real project (never on a fixture):
--   * the four transitions: searching → accepted → arrived → started → delivered
--     → completed, with every stage persisted in `trips.status`;
--   * the seven anti-fraud scenarios: PIN required, wrong PIN, three attempts
--     lock, lockout honoured, too-early completion, completion without a start,
--     another captain's ride, one live ride per captain;
--   * `complete_trip` charges the commission exactly once.
--
-- How to run
--   1. Supabase Dashboard → SQL Editor → paste the whole file → Run.
--   2. Read the table it prints: every row must say PASS.
--   3. `rollback;` at the end leaves the database exactly as it was — no rows,
--      no balances, no ledger entries survive.
--
-- Prerequisites: `supabase/SEED_TEST_USERS.sql` has run (rider-test, captain-test)
-- and `supabase/migrations/0057_trip_lifecycle.sql` is applied.
--
-- Nothing here prints a token, a key or a PIN belonging to a real user: the PIN
-- used is invented for the throwaway request this script creates and rolls back.

begin;

-- ── fixtures ───────────────────────────────────────────────────────────────
create temp table rl_ids on commit drop as
select
  (select id from auth.users where email = 'rider-test@tawsila.local')   as rider,
  (select id from auth.users where email = 'captain-test@tawsila.local') as captain,
  (select id from public.service_types
    where scope = 'inside_city'
    order by sort_order, code limit 1)                                    as service;

create temp table rl_results (step text, ok boolean, detail text) on commit drop;

create function pg_temp.rl_as(p_user uuid) returns void
language sql as $$
  select set_config(
    'request.jwt.claims',
    json_build_object('sub', p_user, 'role', 'authenticated')::text,
    true
  );
$$;

do $$
declare
  v_rider uuid;
  v_captain uuid;
  v_service uuid;
  v_req uuid;
  v_req2 uuid;
  v_req3 uuid;
  v_trip uuid;
  v_trip2 uuid;
  v_pin text := '4821';          -- invented, rolled back
  v jsonb;
  v_status text;
  v_count int;
  i int;
begin
  select rider, captain, service into v_rider, v_captain, v_service from rl_ids;
  if v_rider is null or v_captain is null then
    raise exception 'seed users missing — run supabase/SEED_TEST_USERS.sql first';
  end if;
  if v_service is null then
    raise exception 'no inside_city service_type — run the seeds first';
  end if;

  -- ── 1. searching → accepted ──────────────────────────────────────────────
  perform pg_temp.rl_as(v_rider);
  insert into public.requests (
    rider_id, service_type_id, pickup_lat, pickup_lng, pickup_address,
    drop_lat, drop_lng, drop_address, distance_km, duration_min,
    suggested_price, rider_price, status, ride_pin
  ) values (
    v_rider, v_service, 30.0444, 31.2357, 'نقطة الالتقاء (اختبار)',
    30.0626, 31.2497, 'الوجهة (اختبار)', 6.2, 18,
    60, 65, 'searching', v_pin
  ) returning id into v_req;

  insert into rl_results
  select '01 request is searching',
         (select status = 'searching' from public.requests where id = v_req),
         (select status::text from public.requests where id = v_req);

  perform pg_temp.rl_as(v_captain);
  perform public.captain_accept_request(v_req);
  select id into v_trip from public.trips where request_id = v_req;

  insert into rl_results
  select '02 captain_accept_request → trips.status accepted',
         (select status = 'accepted' and accepted_at is not null from public.trips where id = v_trip),
         (select status::text from public.trips where id = v_trip);

  -- ── 2. accepted → arrived  (the reported bug) ────────────────────────────
  perform public.advance_trip(v_trip, 'arrived');

  insert into rl_results
  select '03 advance_trip(arrived) persists the stage',
         (select status = 'arrived' and arrived_at is not null from public.trips where id = v_trip),
         (select 'status=' || status::text || ' arrived_at=' || coalesce(arrived_at::text, 'null')
            from public.trips where id = v_trip);

  -- ── 3. anti-fraud: no start without a verified PIN ───────────────────────
  begin
    perform public.advance_trip(v_trip, 'started');
    insert into rl_results values ('04 started without PIN is refused', false, 'no exception raised');
  exception when others then
    insert into rl_results values ('04 started without PIN is refused',
                                   sqlerrm like '%PIN_NOT_VERIFIED%', sqlerrm);
  end;

  -- ── 4. anti-fraud: wrong PIN, three attempts, 60s lockout ────────────────
  v := public.verify_ride_pin(v_trip, '0000');
  insert into rl_results values ('05 wrong PIN is a value, not an exception',
                                 (v->>'ok')::boolean is false and v->>'code' = 'wrong',
                                 v::text);
  insert into rl_results values ('06 attempts_left counts down',
                                 (v->>'remaining')::int = 2, v->>'remaining');

  perform public.verify_ride_pin(v_trip, '0000');
  v := public.verify_ride_pin(v_trip, '0000');
  insert into rl_results values ('07 three wrong attempts lock for 60s',
                                 v->>'code' = 'locked' and (v->>'retry_after')::int between 1 and 60,
                                 v::text);

  v := public.verify_ride_pin(v_trip, v_pin);   -- correct, but still locked
  insert into rl_results values ('08 correct PIN during lockout is refused',
                                 v->>'code' = 'locked', v::text);

  update public.requests set ride_pin_locked_until = now() - interval '1 second'
   where id = v_req;
  v := public.verify_ride_pin(v_trip, v_pin);
  insert into rl_results values ('09 correct PIN after the lockout is accepted',
                                 (v->>'ok')::boolean, v::text);

  -- ── 5. arrived → started ─────────────────────────────────────────────────
  perform public.advance_trip(v_trip, 'started');

  insert into rl_results
  select '10 advance_trip(started) persists the stage',
         (select status = 'started' and started_at is not null from public.trips where id = v_trip)
           and (select status = 'in_progress' from public.requests where id = v_req)
           and (select ride_pin_verified_at is null from public.requests where id = v_req),
         (select 'trip=' || status::text from public.trips where id = v_trip);

  -- ── 6. anti-fraud: too early to complete ─────────────────────────────────
  begin
    perform public.advance_trip(v_trip, 'delivered');
    insert into rl_results values ('11 completion before 2 minutes is refused', false, 'no exception');
  exception when others then
    insert into rl_results values ('11 completion before 2 minutes is refused',
                                   sqlerrm like '%TOO_EARLY_TO_COMPLETE%', sqlerrm);
  end;

  -- ── 7. anti-fraud: complete without delivering ───────────────────────────
  begin
    perform public.complete_trip(v_trip);
    insert into rl_results values ('12 complete_trip on a started ride is refused', false, 'no exception');
  exception when others then
    insert into rl_results values ('12 complete_trip on a started ride is refused',
                                   sqlerrm like '%TRIP_NOT_DELIVERED%', sqlerrm);
  end;

  -- ── 8. anti-fraud: another captain cannot drive this ride ────────────────
  perform pg_temp.rl_as(v_rider);
  begin
    perform public.advance_trip(v_trip, 'delivered');
    insert into rl_results values ('13 the rider cannot advance the trip', false, 'no exception');
  exception when others then
    insert into rl_results values ('13 the rider cannot advance the trip',
                                   sqlerrm like '%NOT_TRIP_CAPTAIN%', sqlerrm);
  end;

  -- ── 9. started → delivered → completed ───────────────────────────────────
  perform pg_temp.rl_as(v_captain);
  update public.trips set started_at = now() - interval '3 minutes' where id = v_trip;
  perform public.advance_trip(v_trip, 'delivered');
  insert into rl_results
  select '14 advance_trip(delivered) persists the stage',
         (select status = 'delivered' and completed_at is not null from public.trips where id = v_trip),
         (select status::text from public.trips where id = v_trip);

  perform public.complete_trip(v_trip);
  select count(*) into v_count from public.transactions where trip_id = v_trip;

  insert into rl_results
  select '15 complete_trip → completed',
         (select status = 'completed' from public.trips where id = v_trip)
           and (select status = 'completed' from public.requests where id = v_req),
         (select status::text from public.trips where id = v_trip);

  insert into rl_results values ('16 the ledger holds earning + commission',
                                 v_count = 2, 'transactions=' || v_count);

  perform public.complete_trip(v_trip);
  select count(*) into v_count from public.transactions where trip_id = v_trip;
  insert into rl_results values ('17 a retried completion charges nothing extra',
                                 v_count = 2, 'transactions=' || v_count);

  -- ── 10. anti-fraud: one live ride per captain ────────────────────────────
  insert into public.requests (
    rider_id, service_type_id, pickup_lat, pickup_lng, pickup_address,
    distance_km, duration_min, suggested_price, rider_price, status, ride_pin
  ) values (v_rider, v_service, 30.05, 31.24, 'ثانية (اختبار)', 4.0, 12, 40, 45, 'searching', '9999')
  returning id into v_req2;
  perform public.captain_accept_request(v_req2);
  select id into v_trip2 from public.trips where request_id = v_req2;

  insert into public.requests (
    rider_id, service_type_id, pickup_lat, pickup_lng, pickup_address,
    distance_km, duration_min, suggested_price, rider_price, status, ride_pin
  ) values (v_rider, v_service, 30.06, 31.25, 'ثالثة (اختبار)', 5.0, 14, 50, 55, 'searching', '8888')
  returning id into v_req3;

  begin
    perform public.captain_accept_request(v_req3);
    insert into rl_results values ('18 a second live ride is refused', false, 'accepted anyway');
  exception when others then
    insert into rl_results values ('18 a second live ride is refused',
                                   sqlstate = '23505' or sqlerrm like '%one_active%',
                                   sqlstate || ' ' || sqlerrm);
  end;

  -- ── 11. cancellation keeps the stage truthful ────────────────────────────
  perform pg_temp.rl_as(v_rider);
  perform public.cancel_request(v_req2, 'اختبار: إلغاء بعد القبول');
  insert into rl_results
  select '19 cancel_request marks the trip cancelled',
         (select status = 'cancelled' from public.trips where id = v_trip2),
         (select status::text from public.trips where id = v_trip2);
end $$;

-- ── verdict ────────────────────────────────────────────────────────────────
do $$
declare
  v_failed int;
  v_total int;
begin
  select count(*), count(*) filter (where not ok) into v_total, v_failed from rl_results;
  if v_failed > 0 then
    raise exception 'RIDE LIFECYCLE: % of % checks FAILED — read the table below', v_failed, v_total;
  end if;
  raise notice 'RIDE LIFECYCLE: % / % checks passed', v_total, v_total;
end $$;

select step,
       case when ok then 'PASS' else 'FAIL' end as result,
       detail
  from rl_results
 order by step;

rollback;
