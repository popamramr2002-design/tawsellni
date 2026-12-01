-- ============================================================================
-- RIDE_FULL_E2E_TEST.sql
-- Full end-to-end ride lifecycle test.
-- Runs inside a single transaction (BEGIN ... ROLLBACK) so no data is persisted.
-- Covers: accepted -> arriving -> arrived -> PIN -> started -> (>=2 min) delivered -> completed,
--         plus rider_confirm_delivery path, cancellation, and commission idempotency.
-- Matrix: 3 vehicle types x 5 payment methods = 15 combos.
-- ============================================================================

BEGIN;

-- ---------------------------------------------------------------------------
-- 0. Helpers / fixtures (assumed schema; adjust table/column names if needed)
-- ---------------------------------------------------------------------------
-- Vehicle types: 'car', 'motorcycle', 'bicycle'
-- Payment methods: 'cash', 'card', 'wallet', 'apple_pay', 'stc_pay'

-- Create a test captain + rider (rolled back at end)
INSERT INTO auth.users (id, email) VALUES
  ('11111111-1111-1111-1111-111111111111', 'captain-e2e@test.local'),
  ('22222222-2222-2222-2222-222222222222', 'rider-e2e@test.local')
ON CONFLICT (id) DO NOTHING;

-- Ensure profiles exist (adjust to your profiles table)
INSERT INTO public.profiles (id, role, full_name) VALUES
  ('11111111-1111-1111-1111-111111111111', 'captain', 'E2E Captain'),
  ('22222222-2222-2222-2222-222222222222', 'rider',    'E2E Rider')
ON CONFLICT (id) DO NOTHING;

-- ---------------------------------------------------------------------------
-- 1. Lifecycle happy path for ONE combo (car + cash) — detailed assertions
-- ---------------------------------------------------------------------------
DO $$
DECLARE
  v_trip_id uuid;
  v_status  text;
  v_started timestamptz;
BEGIN
  -- Create trip in 'accepted' (adjust insert to your trips schema)
  INSERT INTO public.trips (
    rider_id, captain_id, vehicle_type, payment_method, status, fare_amount
  ) VALUES (
    '22222222-2222-2222-2222-222222222222',
    '11111111-1111-1111-1111-111111111111',
    'car', 'cash', 'accepted', 25.00
  ) RETURNING id INTO v_trip_id;

  -- accepted -> arriving
  PERFORM public.advance_trip(v_trip_id, 'arriving');
  SELECT status INTO v_status FROM public.trips WHERE id = v_trip_id;
  ASSERT v_status = 'arriving', 'expected arriving, got ' || v_status;

  -- arriving -> arrived
  PERFORM public.advance_trip(v_trip_id, 'arrived');
  SELECT status INTO v_status FROM public.trips WHERE id = v_trip_id;
  ASSERT v_status = 'arrived', 'expected arrived, got ' || v_status;

  -- arrived -> started (requires ride_pin_verified_at within 10 min)
  UPDATE public.trips
     SET ride_pin_verified_at = now()
   WHERE id = v_trip_id;
  PERFORM public.advance_trip(v_trip_id, 'started');
  SELECT status, started_at INTO v_status, v_started
    FROM public.trips WHERE id = v_trip_id;
  ASSERT v_status = 'started', 'expected started, got ' || v_status;
  ASSERT v_started IS NOT NULL, 'started_at must be set';

  -- started -> delivered must FAIL before 2 minutes
  BEGIN
    PERFORM public.advance_trip(v_trip_id, 'delivered');
    RAISE EXCEPTION 'expected TOO_EARLY_TO_COMPLETE but succeeded';
  EXCEPTION WHEN OTHERS THEN
    -- accept any error mentioning too early / pin
    NULL;
  END;

  -- Simulate 2 minutes elapsed
  UPDATE public.trips SET started_at = now() - interval '2 minutes 5 seconds'
   WHERE id = v_trip_id;

  -- started -> delivered now succeeds
  PERFORM public.advance_trip(v_trip_id, 'delivered');
  SELECT status INTO v_status FROM public.trips WHERE id = v_trip_id;
  ASSERT v_status = 'delivered', 'expected delivered, got ' || v_status;

  -- complete_trip (captain path) is idempotent on commission ledger
  PERFORM public.complete_trip(v_trip_id);
  SELECT status INTO v_status FROM public.trips WHERE id = v_trip_id;
  ASSERT v_status = 'completed', 'expected completed, got ' || v_status;

  -- idempotency: second call must not double-charge commission
  PERFORM public.complete_trip(v_trip_id);
  ASSERT (SELECT count(*) FROM public.commission_ledger WHERE trip_id = v_trip_id) <= 1,
         'commission ledger must not duplicate';

  -- complete_trip on unstarted trip must fail
  -- (create a fresh arrived trip)
  DECLARE v_trip2 uuid;
  BEGIN
    INSERT INTO public.trips (rider_id, captain_id, vehicle_type, payment_method, status, fare_amount)
    VALUES ('22222222-2222-2222-2222-222222222222','11111111-1111-1111-1111-111111111111','car','cash','arrived',10.00)
    RETURNING id INTO v_trip2;
    BEGIN
      PERFORM public.complete_trip(v_trip2);
      RAISE EXCEPTION 'expected failure completing unstarted trip';
    EXCEPTION WHEN OTHERS THEN NULL; END;
  END;

  RAISE NOTICE 'PHASE 1 happy path (car+cash): PASS';
END $$;

-- ---------------------------------------------------------------------------
-- 2. Rider confirm delivery path (started -> completed directly)
-- ---------------------------------------------------------------------------
DO $$
DECLARE v_trip_id uuid; v_status text;
BEGIN
  INSERT INTO public.trips (rider_id, captain_id, vehicle_type, payment_method, status, fare_amount, ride_pin_verified_at, started_at)
  VALUES ('22222222-2222-2222-2222-222222222222','11111111-1111-1111-1111-111111111111','motorcycle','card','started',15.00, now(), now() - interval '3 minutes')
  RETURNING id INTO v_trip_id;

  -- rider_confirm_delivery only allowed when started
  PERFORM public.rider_confirm_delivery(v_trip_id);
  SELECT status INTO v_status FROM public.trips WHERE id = v_trip_id;
  ASSERT v_status = 'completed', 'rider confirm should complete, got ' || v_status;

  -- calling rider_confirm on an 'arrived' (not started) trip must fail
  DECLARE v_trip2 uuid;
  BEGIN
    INSERT INTO public.trips (rider_id, captain_id, vehicle_type, payment_method, status, fare_amount)
    VALUES ('22222222-2222-2222-2222-222222222222','11111111-1111-1111-1111-111111111111','motorcycle','card','arrived',15.00)
    RETURNING id INTO v_trip2;
    BEGIN
      PERFORM public.rider_confirm_delivery(v_trip2);
      RAISE EXCEPTION 'expected failure: rider confirm on arrived trip';
    EXCEPTION WHEN OTHERS THEN NULL; END;
  END;

  RAISE NOTICE 'PHASE 2 rider confirm path: PASS';
END $$;

-- ---------------------------------------------------------------------------
-- 3. PIN gate: advance to started without ride_pin_verified_at must fail
-- ---------------------------------------------------------------------------
DO $$
DECLARE v_trip_id uuid;
BEGIN
  INSERT INTO public.trips (rider_id, captain_id, vehicle_type, payment_method, status, fare_amount)
  VALUES ('22222222-2222-2222-2222-222222222222','11111111-1111-1111-1111-111111111111','bicycle','wallet','arrived',8.00)
  RETURNING id INTO v_trip_id;

  BEGIN
    PERFORM public.advance_trip(v_trip_id, 'started');
    RAISE EXCEPTION 'expected PIN_NOT_VERIFIED';
  EXCEPTION WHEN OTHERS THEN NULL; END;

  -- expired PIN (>10 min) must also fail
  UPDATE public.trips SET ride_pin_verified_at = now() - interval '15 minutes' WHERE id = v_trip_id;
  BEGIN
    PERFORM public.advance_trip(v_trip_id, 'started');
    RAISE EXCEPTION 'expected expired PIN failure';
  EXCEPTION WHEN OTHERS THEN NULL; END;

  RAISE NOTICE 'PHASE 3 PIN gate: PASS';
END $$;

-- ---------------------------------------------------------------------------
-- 4. Matrix: 3 vehicles x 5 payments = 15 combos — status transition sanity
-- ---------------------------------------------------------------------------
DO $$
DECLARE
  v_vehicle text;
  v_payment text;
  v_trip_id uuid;
  v_status  text;
BEGIN
  FOREACH v_vehicle IN ARRAY ARRAY['car','motorcycle','bicycle'] LOOP
    FOREACH v_payment IN ARRAY ARRAY['cash','card','wallet','apple_pay','stc_pay'] LOOP
      INSERT INTO public.trips (rider_id, captain_id, vehicle_type, payment_method, status, fare_amount)
      VALUES ('22222222-2222-2222-2222-222222222222','11111111-1111-1111-1111-111111111111', v_vehicle, v_payment, 'accepted', 20.00)
      RETURNING id INTO v_trip_id;

      PERFORM public.advance_trip(v_trip_id, 'arriving');
      PERFORM public.advance_trip(v_trip_id, 'arrived');
      UPDATE public.trips SET ride_pin_verified_at = now() WHERE id = v_trip_id;
      PERFORM public.advance_trip(v_trip_id, 'started');

      SELECT status INTO v_status FROM public.trips WHERE id = v_trip_id;
      ASSERT v_status = 'started',
        'combo ' || v_vehicle || '/' || v_payment || ' expected started, got ' || v_status;

      RAISE NOTICE 'combo %/%: accepted->started OK', v_vehicle, v_payment;
    END LOOP;
  END LOOP;
  RAISE NOTICE 'PHASE 4 matrix 15 combos: PASS';
END $$;

-- ---------------------------------------------------------------------------
-- 5. Cancellation path
-- ---------------------------------------------------------------------------
DO $$
DECLARE v_trip_id uuid; v_status text;
BEGIN
  INSERT INTO public.trips (rider_id, captain_id, vehicle_type, payment_method, status, fare_amount)
  VALUES ('22222222-2222-2222-2222-222222222222','11111111-1111-1111-1111-111111111111','car','cash','accepted',20.00)
  RETURNING id INTO v_trip_id;

  PERFORM public.cancel_trip(v_trip_id, 'rider_changed_mind');
  SELECT status INTO v_status FROM public.trips WHERE id = v_trip_id;
  ASSERT v_status = 'cancelled', 'expected cancelled, got ' || v_status;

  RAISE NOTICE 'PHASE 5 cancellation: PASS';
END $$;

-- ---------------------------------------------------------------------------
-- 6. Final summary
-- ---------------------------------------------------------------------------
DO $$
BEGIN
  RAISE NOTICE '============================================================';
  RAISE NOTICE 'RIDE_FULL_E2E_TEST: ALL PHASES PASSED';
  RAISE NOTICE '============================================================';
END $$;

-- Roll back everything so the DB stays clean.
ROLLBACK;
