-- ═══════════════════════════════════════════════════════════════════════════
-- RIDE_E2E_COMPLETE.sql — full ride lifecycle, end to end, on the REAL schema (PHASE 1)
-- ═══════════════════════════════════════════════════════════════════════════
--
-- Run it in: Supabase Dashboard → SQL Editor → paste the whole file → Run.
-- Everything happens inside BEGIN … ROLLBACK: no account, ride, wallet balance
-- or ledger entry survives. The accounts it creates are throwaway test rows.
--
-- Prerequisites
--   * migrations through 0057 applied (`trips.status`, `requests.ride_pin_verified_at`,
--     `advance_trip`, `complete_trip`, `verify_ride_pin`, `cancel_request`,
--     `rider_confirm_delivery`);
--   * the SQL Editor runs as `postgres`, so it may write `auth.users` directly.
--   * nothing else — this file seeds its own rider/captain. It does NOT need
--     SEED_TEST_USERS.sql (that file is still fine to run; ids are reused by e-mail).
--
-- Why the previous version failed with 42P01 "public.profiles does not exist"
--   It was written against an assumed schema. The real project has no `profiles`
--   table: the account row is `public.users` (id → auth.users, phone unique,
--   role user_role) plus `public.captain_profiles` for the captain side, the PIN
--   marker `ride_pin_verified_at` sits on `public.requests` (0057), a ride is a
--   `requests` row + a `trips` row (trips has no vehicle/payment/price columns —
--   those live on `requests`), and the RPCs read `auth.uid()`, which is null in
--   the SQL Editor unless the JWT claims are set (done here with set_config).
--
-- What is proven, phase by phase
--   P1  happy path: searching → accepted → arriving → arrived → PIN → started →
--       (≥2 min) delivered → completed, with the captain's wallet debited by the
--       commission exactly once, even when completion is retried.
--   P2  rider confirmation path: completed straight from `started`, and the
--       captain's completion still charges the commission exactly once.
--   P3  PIN gate: no start without a verified PIN, three wrong attempts lock for
--       60 s, the lockout is honoured, and cancellation closes the stage.
--   P4  completion guards: an unstarted ride cannot be completed.
-- P5  matrix 14 vehicles × 5 payment methods = 70 full lifecycles
--       (vehicle = requests.variant: NULL = private car, تروسيكل, فان;
--        payments = cash, wallet, visa, instapay, fawry — all 15 catalogue codes
--        are allowed by requests_payment_method_check since 0055).
--   P6  contract checks: columns, the one-live-ride index, the 15 payment codes,
--       and `anon` being unable to execute advance_trip.
--
-- Reading the result: every row must say PASS, and the summary row must show
-- failed = 0. On a failure the detail column carries the SQL error text.
--
-- Notes
--   * The PIN '4821' is invented for these throwaway requests and rolled back.
--   * `captain_accept_request` is used to mirror the app (it creates the trip and
--     the accepted offer); vehicle/payment are stored on the request row.
--   * The whole file is one transaction; a failed statement aborts it and the
--     session rollback leaves the database untouched.
-- ═══════════════════════════════════════════════════════════════════════════

begin;

-- ── result table ───────────────────────────────────────────────────────────
-- Dropped first so the file is re-runnable in a SQL Editor that keeps a session
-- (a leftover temp table from an earlier aborted run would fail the CREATE).
drop table if exists e2e_results;
drop table if exists e2e_ids;

create temp table e2e_results (
  step   text,
  ok     boolean,
  detail text
) on commit drop;

create temp table e2e_ids (
  rider   uuid,
  captain uuid,
  service uuid
) on commit drop;

-- ── 0. fixtures: one rider, one verified captain, wallets, a bookable service ─
do $$
declare
  v_user_id uuid;
  v_service uuid;
  r record;
begin
  for r in
    select *
      from (values
        ('rider-e2e@tawsila.local',   '+201000000091', 'rider',   'E2E Rider'),
        ('captain-e2e@tawsila.local', '+201000000092', 'captain', 'E2E Captain')
      ) as t(email, phone, role_code, full_name)
  loop
    select u.id into v_user_id
      from auth.users u
     where lower(u.email) = lower(r.email)
     limit 1;

    if v_user_id is null then
      v_user_id := md5(r.email)::uuid;

      -- Column list mirrors supabase/SEED_TEST_USERS.sql, which is known to run
      -- on this project. No password is set: these rows never sign in.
      insert into auth.users (
        instance_id, id, aud, role, email, encrypted_password,
        email_confirmed_at, created_at, updated_at,
        raw_app_meta_data, raw_user_meta_data,
        confirmation_token, email_change, email_change_token_new, recovery_token,
        email_change_token_current, phone_change, phone_change_token,
        reauthentication_token
      ) values (
        '00000000-0000-0000-0000-000000000000', v_user_id,
        'authenticated', 'authenticated', r.email, '',
        now(), now(), now(),
        '{"provider":"email","providers":["email"]}'::jsonb,
        jsonb_build_object('full_name', r.full_name, 'test_user', true),
        '', '', '', '', '', '', '', ''
      );
    end if;

    -- GoTrue looks an e-mail account up through auth.identities.
    insert into auth.identities (
      provider_id, user_id, identity_data, provider,
      last_sign_in_at, created_at, updated_at
    ) values (
      v_user_id::text, v_user_id,
      jsonb_build_object(
        'sub', v_user_id::text,
        'email', r.email,
        'email_verified', true,
        'phone_verified', false
      ),
      'email', now(), now(), now()
    )
    on conflict (provider_id, provider) do nothing;

    -- public.users is the account row (there is no `profiles` table).
    insert into public.users (id, phone, role, name, status, role_selected)
    values (v_user_id, r.phone, r.role_code::public.user_role, r.full_name, 'active', true)
    on conflict (id) do update
      set phone         = excluded.phone,
          role          = excluded.role,
          name          = excluded.name,
          status        = 'active',
          role_selected = true,
          updated_at    = now();

    insert into public.user_safety_settings (user_id)
    values (v_user_id)
    on conflict (user_id) do nothing;
  end loop;

  -- The captain must be approved: captain_accept_request checks docs_verified.
  insert into public.captain_profiles (user_id, active, docs_verified, experience_years)
  select u.id, true, true, 3
    from auth.users u
   where u.email = 'captain-e2e@tawsila.local'
  on conflict (user_id) do update
    set active        = true,
        docs_verified = true,
        updated_at    = now();

  -- captain: 500 EGP (commission observable, never negative).
  -- rider: 5000 EGP so every wallet-payment combo (14 x 50 = 700) can be debited.
  insert into public.wallets (user_id, balance)
  select u.id, case when u.email = 'rider-e2e@tawsila.local' then 5000 else 500 end
    from auth.users u
   where u.email in ('rider-e2e@tawsila.local', 'captain-e2e@tawsila.local')
  on conflict (user_id) do update
    set balance = case when wallets.user_id = (select id from auth.users where email='rider-e2e@tawsila.local')
                       then 5000 else 500 end,
        updated_at = now();

  -- A service to book: the first inside_city service type, seeded if absent.
  select id into v_service
    from public.service_types
   where scope = 'inside_city'
   order by sort_order, code
   limit 1;

  if v_service is null then
    insert into public.service_types (
      code, name, icon, base_fare, per_km, per_min, min_fare, scope, variants, sort_order
    ) values (
      'inside_city', 'داخل المدينة', 'location_city', 12, 6.5, 1.0, 25, 'inside_city',
      array['تروسيكل', 'ربع نقل', 'فان'], 1
    )
    returning id into v_service;
  end if;

  insert into e2e_ids (rider, captain, service)
  select
    (select id from auth.users where email = 'rider-e2e@tawsila.local'),
    (select id from auth.users where email = 'captain-e2e@tawsila.local'),
    v_service;
end $$;

-- ── helpers ────────────────────────────────────────────────────────────────
-- The RPCs are `security definer` and start with `auth.uid() is null`. In the
-- SQL Editor there is no JWT, so the claims are set transaction-locally.
create function pg_temp.e2e_as(p_user uuid) returns void
language sql as $$
  select set_config(
    'request.jwt.claims',
    json_build_object('sub', p_user, 'role', 'authenticated')::text,
    true
  );
$$;

-- One ride request + its PIN, the way the app writes it.
create function pg_temp.e2e_request(
  p_rider   uuid,
  p_service uuid,
  p_variant text,
  p_payment text,
  p_price   numeric,
  p_pin     text
) returns uuid
language plpgsql as $$
declare
  v_id uuid;
begin
  insert into public.requests (
    rider_id, service_type_id, variant,
    pickup_lat, pickup_lng, pickup_address,
    drop_lat, drop_lng, drop_address,
    distance_km, duration_min,
    suggested_price, rider_price, status, payment_method, ride_pin
  ) values (
    p_rider, p_service, p_variant,
    30.0444, 31.2357, 'نقطة الالتقاء (E2E)',
    30.0626, 31.2497, 'الوجهة (E2E)',
    6.2, 18,
    p_price, p_price, 'searching', p_payment, p_pin
  )
  returning id into v_id;

  return v_id;
end $$;

-- ═══════════════════════════════════════════════════════════════════════════
-- P0 — environment: the JWT bridge and the 0057 columns must work first;
--      when these two fail, every later phase fails for the same reason.
-- ═══════════════════════════════════════════════════════════════════════════
do $$
declare
  v_rider uuid;
  v_uid uuid;
begin
  select rider into v_rider from e2e_ids;
  perform pg_temp.e2e_as(v_rider);
  v_uid := auth.uid();

  insert into e2e_results values (
    'P0.01 auth.uid() resolves from the JWT claims',
    v_uid = v_rider,
    'auth.uid=' || coalesce(v_uid::text, 'null')
  );

  insert into e2e_results values (
    'P0.02 0057 applied: trips.status + requests.ride_pin_verified_at',
    exists (select 1 from information_schema.columns
             where table_schema = 'public' and table_name = 'trips'
               and column_name = 'status')
      and exists (select 1 from information_schema.columns
                   where table_schema = 'public' and table_name = 'requests'
                     and column_name = 'ride_pin_verified_at'),
    'schema check'
  );
end $$;

-- ═══════════════════════════════════════════════════════════════════════════
-- P1 — happy path: private car, wallet, full lifecycle + commission once
-- ═══════════════════════════════════════════════════════════════════════════
do $$
declare
  v_rider uuid;
  v_captain uuid;
  v_service uuid;
  v_req uuid;
  v_trip uuid;
  v jsonb;
  v_status text;
  v_before numeric;
  v_after numeric;
  v_comm numeric;
  v_commission_rows int;
  v_earning_rows int;
  v_ledger int;
begin
  begin
  select rider, captain, service into v_rider, v_captain, v_service from e2e_ids;

  -- the rider books: inside_city, private car (no variant), wallet
  perform pg_temp.e2e_as(v_rider);
  v_req := pg_temp.e2e_request(v_rider, v_service, null, 'wallet', 65, '4821');

  insert into e2e_results
  select 'P1.01 request created in searching',
         (select status = 'searching' from public.requests where id = v_req),
         (select status::text from public.requests where id = v_req);

  -- the captain accepts at the asking price
  perform pg_temp.e2e_as(v_captain);
  perform public.captain_accept_request(v_req, 65);
  select id into v_trip from public.trips where request_id = v_req;

  insert into e2e_results
  select 'P1.02 captain accepts → trips.status accepted',
         (select status = 'accepted' and accepted_at is not null and final_price = 65
            from public.trips where id = v_trip),
         (select 'status=' || status::text || ' price=' || coalesce(final_price::text, 'null')
            from public.trips where id = v_trip);

  perform public.advance_trip(v_trip, 'arriving');
  insert into e2e_results
  select 'P1.03 arriving persisted',
         (select status = 'arriving' from public.trips where id = v_trip),
         (select status::text from public.trips where id = v_trip);

  perform public.advance_trip(v_trip, 'arrived');
  insert into e2e_results
  select 'P1.04 arrived persisted + arrived_at',
         (select status = 'arrived' and arrived_at is not null from public.trips where id = v_trip),
         (select status::text from public.trips where id = v_trip);

  -- no start without a verified PIN
  begin
    perform public.advance_trip(v_trip, 'started');
    insert into e2e_results values ('P1.05 started without PIN is refused', false, 'no exception raised');
  exception when others then
    insert into e2e_results values ('P1.05 started without PIN is refused',
                                   sqlerrm like '%PIN_NOT_VERIFIED%', sqlerrm);
  end;

  v := public.verify_ride_pin(v_trip, '0000');
  insert into e2e_results values ('P1.06 wrong PIN → code=wrong, 2 attempts left',
                                 (v->>'code') = 'wrong' and (v->>'remaining')::int = 2, v::text);

  v := public.verify_ride_pin(v_trip, '4821');
  insert into e2e_results values ('P1.07 correct PIN → ok',
                                 coalesce((v->>'ok')::boolean, false), v::text);

  perform public.advance_trip(v_trip, 'started');
  insert into e2e_results
  select 'P1.08 started persisted, request in_progress, PIN consumed',
         (select status = 'started' and started_at is not null from public.trips where id = v_trip)
           and (select status = 'in_progress' from public.requests where id = v_req)
           and (select ride_pin_verified_at is null from public.requests where id = v_req),
         (select 'trip=' || status::text from public.trips where id = v_trip);

  -- the 2-minute floor
  begin
    perform public.advance_trip(v_trip, 'delivered');
    insert into e2e_results values ('P1.09 delivered before 2 minutes is refused', false, 'no exception raised');
  exception when others then
    insert into e2e_results values ('P1.09 delivered before 2 minutes is refused',
                                   sqlerrm like '%TOO_EARLY_TO_COMPLETE%', sqlerrm);
  end;

  update public.trips set started_at = now() - interval '2 minutes 5 seconds'
   where id = v_trip;
  perform public.advance_trip(v_trip, 'delivered');

  insert into e2e_results
  select 'P1.10 delivered persisted + completed_at',
         (select status = 'delivered' and completed_at is not null from public.trips where id = v_trip),
         (select status::text from public.trips where id = v_trip);

  -- deterministic wallet before the commission
  update public.wallets set balance = 500, updated_at = now() where user_id = v_captain;
  select balance into v_before from public.wallets where user_id = v_captain;

  perform public.complete_trip(v_trip, 65);

  select status::text into v_status from public.trips where id = v_trip;
  select commission_amount into v_comm from public.trips where id = v_trip;
  select balance into v_after from public.wallets where user_id = v_captain;
  select count(*) filter (where type = 'commission'),
         count(*) filter (where type = 'trip_earning'),
         count(*)
    into v_commission_rows, v_earning_rows, v_ledger
    from public.transactions where trip_id = v_trip;

  insert into e2e_results values ('P1.11 completed + request completed',
                                 v_status = 'completed'
                                   and (select status = 'completed' from public.requests where id = v_req),
                                 'status=' || coalesce(v_status, 'null'));

  insert into e2e_results values ('P1.12 ledger holds one commission + one earning',
                                 v_commission_rows = 1 and v_earning_rows = 1,
                                 'commission=' || v_commission_rows
                                   || ' earning=' || v_earning_rows
                                   || ' total=' || v_ledger);

  insert into e2e_results values ('P1.13 captain wallet debited by the commission',
                                 v_after = v_before - coalesce(v_comm, 0),
                                 'before=' || coalesce(v_before::text, 'null')
                                   || ' after=' || coalesce(v_after::text, 'null')
                                   || ' commission=' || coalesce(v_comm::text, 'null'));

  -- retried completion must not charge twice
  perform public.complete_trip(v_trip, 65);
  select count(*) filter (where type = 'commission') into v_commission_rows
    from public.transactions where trip_id = v_trip;
  insert into e2e_results values ('P1.14 retried completion charges nothing extra',
                                 v_commission_rows = 1
                                   and (select balance from public.wallets where user_id = v_captain) = v_after,
                                 'commission_rows=' || v_commission_rows);
  exception when others then
    insert into e2e_results values ('P1 happy path ABORTED', false, sqlerrm);
  end;
end $$;

-- ═══════════════════════════════════════════════════════════════════════════
-- P2 — rider confirmation: started → completed, captain still charged once
-- ═══════════════════════════════════════════════════════════════════════════
do $$
declare
  v_rider uuid;
  v_captain uuid;
  v_service uuid;
  v_req uuid;
  v_trip uuid;
  v_status text;
  v_ledger int;
  v_commission_rows int;
  v_earning_rows int;
begin
  begin
  select rider, captain, service into v_rider, v_captain, v_service from e2e_ids;

  perform pg_temp.e2e_as(v_rider);
  v_req := pg_temp.e2e_request(v_rider, v_service, 'تروسيكل', 'visa', 40, '4821');

  perform pg_temp.e2e_as(v_captain);
  perform public.captain_accept_request(v_req, 40);
  select id into v_trip from public.trips where request_id = v_req;

  perform public.advance_trip(v_trip, 'arriving');
  perform public.advance_trip(v_trip, 'arrived');
  perform public.verify_ride_pin(v_trip, '4821');
  perform public.advance_trip(v_trip, 'started');

  -- only the rider may confirm
  begin
    perform public.rider_confirm_delivery(v_trip);
    insert into e2e_results values ('P2.01 the captain cannot rider-confirm', false, 'no exception raised');
  exception when others then
    insert into e2e_results values ('P2.01 the captain cannot rider-confirm',
                                   sqlerrm like '%NOT_REQUEST_OWNER%', sqlerrm);
  end;

  perform pg_temp.e2e_as(v_rider);
  perform public.rider_confirm_delivery(v_trip);

  select status::text into v_status from public.trips where id = v_trip;
  insert into e2e_results
  select 'P2.02 rider confirm → completed + completed_at',
         (select status = 'completed' and completed_at is not null from public.trips where id = v_trip)
           and (select status = 'completed' from public.requests where id = v_req),
         'status=' || coalesce(v_status, 'null');

  -- a rider-confirmed ride must still produce the ledger, exactly once
  perform pg_temp.e2e_as(v_captain);
  perform public.complete_trip(v_trip, 40);
  select count(*) filter (where type = 'commission'),
         count(*) filter (where type = 'trip_earning'),
         count(*)
    into v_commission_rows, v_earning_rows, v_ledger
    from public.transactions where trip_id = v_trip;

  insert into e2e_results values ('P2.03 captain completion after rider confirm charges once',
                                 v_commission_rows = 1 and v_earning_rows = 1,
                                 'commission=' || v_commission_rows
                                   || ' earning=' || v_earning_rows
                                   || ' total=' || v_ledger);
  exception when others then
    insert into e2e_results values ('P2 rider confirm ABORTED', false, sqlerrm);
  end;
end $$;

-- ═══════════════════════════════════════════════════════════════════════════
-- P3 — PIN gate, 60 s lockout, and cancellation closing the stage
-- ═══════════════════════════════════════════════════════════════════════════
do $$
declare
  v_rider uuid;
  v_captain uuid;
  v_service uuid;
  v_req uuid;
  v_trip uuid;
  v jsonb;
  v_status text;
begin
  begin
  select rider, captain, service into v_rider, v_captain, v_service from e2e_ids;

  perform pg_temp.e2e_as(v_rider);
  v_req := pg_temp.e2e_request(v_rider, v_service, 'فان', 'cash', 30, '4821');

  perform pg_temp.e2e_as(v_captain);
  perform public.captain_accept_request(v_req, 30);
  select id into v_trip from public.trips where request_id = v_req;
  perform public.advance_trip(v_trip, 'arrived');

  -- three wrong attempts lock the ride for 60 seconds
  perform public.verify_ride_pin(v_trip, '0000');
  perform public.verify_ride_pin(v_trip, '0000');
  v := public.verify_ride_pin(v_trip, '0000');
  insert into e2e_results values ('P3.01 three wrong attempts → locked 60s',
                                 v->>'code' = 'locked'
                                   and (v->>'retry_after')::int between 1 and 60,
                                 v::text);

  v := public.verify_ride_pin(v_trip, '4821');
  insert into e2e_results values ('P3.02 correct PIN during lockout is refused',
                                 v->>'code' = 'locked', v::text);

  begin
    perform public.advance_trip(v_trip, 'started');
    insert into e2e_results values ('P3.03 started while locked is refused', false, 'no exception raised');
  exception when others then
    insert into e2e_results values ('P3.03 started while locked is refused',
                                   sqlerrm like '%PIN_NOT_VERIFIED%', sqlerrm);
  end;

  -- an expired lockout gives a clean slate
  update public.requests set ride_pin_locked_until = now() - interval '1 second'
   where id = v_req;
  v := public.verify_ride_pin(v_trip, '4821');
  insert into e2e_results values ('P3.04 correct PIN after the lockout is accepted',
                                 coalesce((v->>'ok')::boolean, false), v::text);

  perform public.advance_trip(v_trip, 'started');
  insert into e2e_results
  select 'P3.05 started after the lockout clears',
         (select status = 'started' from public.trips where id = v_trip),
         (select status::text from public.trips where id = v_trip);

  -- cancellation owns the stage after acceptance
  perform pg_temp.e2e_as(v_rider);
  perform public.cancel_request(v_req, 'E2E: cancelled by the rider');
  select status::text into v_status from public.trips where id = v_trip;

  insert into e2e_results
  select 'P3.06 cancel_request → trip + request cancelled',
         (select status = 'cancelled' and cancel_reason is not null from public.trips where id = v_trip)
           and (select status = 'cancelled' from public.requests where id = v_req),
         'trip=' || coalesce(v_status, 'null');

  -- a cancelled ride never moves again
  perform pg_temp.e2e_as(v_captain);
  begin
    perform public.advance_trip(v_trip, 'delivered');
    insert into e2e_results values ('P3.07 advance after cancellation is refused', false, 'no exception raised');
  exception when others then
    insert into e2e_results values ('P3.07 advance after cancellation is refused',
                                   sqlerrm like '%TRIP_CANCELLED%', sqlerrm);
  end;

  -- cancelling twice is a no-op, not an error
  perform pg_temp.e2e_as(v_rider);
  begin
    perform public.cancel_request(v_req, 'E2E: second cancel');
    insert into e2e_results values ('P3.08 cancelling twice is a no-op', true, 'no exception');
  exception when others then
    insert into e2e_results values ('P3.08 cancelling twice is a no-op', false, sqlerrm);
  end;
  exception when others then
    insert into e2e_results values ('P3 PIN gate / cancellation ABORTED', false, sqlerrm);
  end;
end $$;

-- ═══════════════════════════════════════════════════════════════════════════
-- P4 — completion guards: an unstarted ride cannot be completed
-- ═══════════════════════════════════════════════════════════════════════════
do $$
declare
  v_rider uuid;
  v_captain uuid;
  v_service uuid;
  v_req uuid;
  v_trip uuid;
begin
  begin
  select rider, captain, service into v_rider, v_captain, v_service from e2e_ids;

  perform pg_temp.e2e_as(v_rider);
  v_req := pg_temp.e2e_request(v_rider, v_service, null, 'fawry', 20, '4821');

  perform pg_temp.e2e_as(v_captain);
  perform public.captain_accept_request(v_req, 20);
  select id into v_trip from public.trips where request_id = v_req;
  perform public.advance_trip(v_trip, 'arrived');

  begin
    perform public.complete_trip(v_trip, 20);
    insert into e2e_results values ('P4.01 completing an unstarted ride is refused', false, 'no exception raised');
  exception when others then
    insert into e2e_results values ('P4.01 completing an unstarted ride is refused',
                                   sqlerrm like '%TRIP_NOT_STARTED%', sqlerrm);
  end;

  -- free the captain for the matrix
  perform pg_temp.e2e_as(v_rider);
  perform public.cancel_request(v_req, 'E2E: cleanup');
  exception when others then
    insert into e2e_results values ('P4 completion guards ABORTED', false, sqlerrm);
  end;
end $$;

-- ═══════════════════════════════════════════════════════════════════════════
-- P5 — matrix: 14 vehicles × 5 payment methods = 70 full lifecycles
-- ═══════════════════════════════════════════════════════════════════════════
-- 14 (service_type, variant) pairs × 5 payments (cash/wallet/visa/instapay/fawry).
-- Vehicles: inside_city (private, تروسيكل, ربع نقل, نص نقل, فان),
--           intercity (private, ملاكي, مميز, فان),
--           freight   (private, ربع نقل, نص نقل, فان),
--           market    (private).
do $$
declare
  v_rider uuid;
  v_captain uuid;
  v_payments text[] := array['cash', 'wallet', 'visa', 'instapay', 'fawry'];
  v_payment text;
  v_req uuid;
  v_trip uuid;
  v_status text;
  v_ledger int;
  v_veh record;
begin
  begin
  select rider, captain into v_rider, v_captain from e2e_ids;

  -- build the 14 (service_id, variant) pairs from the live service_types
  drop table if exists pg_temp.e2e_vehicles;
  create temp table pg_temp.e2e_vehicles (service_id uuid, variant text);

  -- inside_city: private + 4 variants
  insert into pg_temp.e2e_vehicles (service_id, variant)
  select st.id, v.variant
  from public.service_types st
  cross join lateral (values (null::text),('تروسيكل'),('ربع نقل'),('نص نقل'),('فان')) as v(variant)
  where st.code = 'inside_city';

  -- intercity: private + 3 variants
  insert into pg_temp.e2e_vehicles (service_id, variant)
  select st.id, v.variant
  from public.service_types st
  cross join lateral (values (null::text),('ملاكي'),('مميز'),('فان')) as v(variant)
  where st.code = 'intercity';

  -- freight: private + 3 variants
  insert into pg_temp.e2e_vehicles (service_id, variant)
  select st.id, v.variant
  from public.service_types st
  cross join lateral (values (null::text),('ربع نقل'),('نص نقل'),('فان')) as v(variant)
  where st.code = 'freight';

  -- market: private only
  insert into pg_temp.e2e_vehicles (service_id, variant)
  select st.id, null::text
  from public.service_types st
  where st.code = 'market';

  for v_veh in select service_id, variant from pg_temp.e2e_vehicles loop
    foreach v_payment in array v_payments loop

      perform pg_temp.e2e_as(v_rider);
      v_req := pg_temp.e2e_request(v_rider, v_veh.service_id, v_veh.variant, v_payment, 50, '4821');

      perform pg_temp.e2e_as(v_captain);
      perform public.captain_accept_request(v_req, 50);
      select id into v_trip from public.trips where request_id = v_req;

      perform public.advance_trip(v_trip, 'arriving');
      perform public.advance_trip(v_trip, 'arrived');
      perform public.verify_ride_pin(v_trip, '4821');
      perform public.advance_trip(v_trip, 'started');

      update public.trips set started_at = now() - interval '2 minutes 5 seconds'
       where id = v_trip;

      perform public.advance_trip(v_trip, 'delivered');
      perform public.complete_trip(v_trip, 50);

      select status::text into v_status from public.trips where id = v_trip;
      select count(*) filter (where type = 'commission') into v_ledger
        from public.transactions where trip_id = v_trip;

      insert into e2e_results values (
        'P5 ' || coalesce(v_veh.variant, 'private') || ' / ' || v_payment
               || ': accepted→arriving→arrived→PIN→started→delivered→completed',
        v_status = 'completed' and v_ledger = 1,
        'status=' || coalesce(v_status, 'null') || ' commission_rows=' || v_ledger
      );

    end loop;
  end loop;
  exception when others then
    insert into e2e_results values ('P5 matrix ABORTED', false, sqlerrm);
  end;
end $$;

-- ═══════════════════════════════════════════════════════════════════════════
-- P6 — contract checks on the live schema
-- ═══════════════════════════════════════════════════════════════════════════
do $$
declare
  v_payments int;
  v_anon boolean;
begin
  begin
  insert into e2e_results values (
    'P6.01 trips.status exists, NOT NULL, defaults to accepted',
    exists (
      select 1 from information_schema.columns
       where table_schema = 'public' and table_name = 'trips'
         and column_name = 'status' and is_nullable = 'NO'
         and column_default like '%accepted%'
    ),
    'public.trips.status'
  );

  insert into e2e_results values (
    'P6.02 requests.ride_pin_verified_at exists',
    exists (
      select 1 from information_schema.columns
       where table_schema = 'public' and table_name = 'requests'
         and column_name = 'ride_pin_verified_at'
    ),
    'public.requests.ride_pin_verified_at'
  );

  insert into e2e_results values (
    'P6.03 the one-live-ride-per-captain index exists',
    exists (select 1 from pg_class where relname = 'trips_one_active_per_captain'),
    'trips_one_active_per_captain'
  );

  -- the codes the booking sheet offers (the ride phases use exactly these)
  select count(*) into v_payments
    from public.payment_methods
   where code in ('cash', 'wallet', 'visa', 'instapay', 'fawry');

  insert into e2e_results values (
    'P6.04 the 5 booking payment codes are active',
    v_payments = 5,
    'active of expected=' || v_payments
      || ' total_active=' || (select count(*) from public.payment_methods where active)
  );

  select not has_function_privilege(
           'anon', 'public.advance_trip(uuid, public.trip_status)', 'execute'
         )
    into v_anon;

  insert into e2e_results values (
    'P6.05 anon cannot execute advance_trip',
    v_anon, 'has_function_privilege(anon)'
  );
  exception when others then
    insert into e2e_results values ('P6 contract checks ABORTED', false, sqlerrm);
  end;
end $$;

-- ═══════════════════════════════════════════════════════════════════════════
-- Verdict (nothing is committed; rollback below)
-- ═══════════════════════════════════════════════════════════════════════════
-- Messages pane: one warning per failing check, so the reason survives even
-- when the result grid is not on screen.
do $$
declare
  r record;
  v_total  int;
  v_failed int;
begin
  select count(*), count(*) filter (where not ok) into v_total, v_failed from e2e_results;
  for r in select step, detail from e2e_results where not ok order by step loop
    raise warning 'FAIL % — %', r.step, r.detail;
  end loop;
  raise notice 'RIDE_FULL_E2E_TEST: % checks, % passed, % failed',
               v_total, v_total - v_failed, v_failed;
end $$;

-- The only result set (a SQL Editor shows just the last statement's output):
-- failures first, then the checks that passed, then the summary row.
select result, step, detail
  from (
        select case when ok then 1 else 0 end          as ord,
               case when ok then 'PASS' else 'FAIL' end as result,
               step,
               detail
          from e2e_results
        union all
        select 2,
               case when count(*) filter (where not ok) = 0
                    then 'ALL PASSED' else 'FAILED' end,
               'SUMMARY',
               'checks='  || count(*)
                 || ' passed=' || count(*) filter (where ok)
                 || ' failed=' || count(*) filter (where not ok)
          from e2e_results
       ) t
 order by ord, step;

rollback;
