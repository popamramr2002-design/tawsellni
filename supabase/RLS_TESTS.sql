-- ═══════════════════════════════════════════════════════════════════════════
-- RLS_TESTS.sql — Phase 12 Part E (E2): ten RLS scenarios over three accounts
--
-- HOW TO RUN (manual, Supabase SQL editor on myptlgscewojxsisulwt):
--   Run ONE block at a time. Every block is wrapped in `begin … rollback`, so
--   nothing is written and the database is left exactly as it was found.
--   `set local` is transaction-scoped: outside the block it has no effect.
--
--   The pattern is the one PostgREST uses per request:
--     set local role authenticated;
--     select set_config('request.jwt.claims',
--                       '{"sub":"<uuid>","role":"authenticated"}', true);
--   so auth.uid() inside the policy returns <uuid>.
--
-- ACCOUNTS (seeded by supabase/SEED_TEST_USERS.sql, password: whatever you set in app.seed_password):
--   rider-test    95f920d7-e480-0873-46c5-64920fe5a4cb
--   captain-test  827840aa-385d-aed3-0954-7e095687ca8e
--   parent-test   ca808d49-ada1-7583-af72-5535ea9cc6fa
--   admin-test    0bb28d5f-04e0-f378-f7e2-9ca81483af4e
--
-- MEASURED RESULTS: supabase/RLS_TEST_RESULTS.md (2026-11-26, 10/10).
-- ═══════════════════════════════════════════════════════════════════════════


-- ───────────────────────────────────────────────────────────────────────────
-- S1 — a rider reads their own row                              Expected: 1
--     Policy: users."read own user" → id = auth.uid() or is_admin()
--     Measured 2026-11-26: 1
-- ───────────────────────────────────────────────────────────────────────────
begin;
  set local role authenticated;
  select set_config('request.jwt.claims',
    '{"sub":"95f920d7-e480-0873-46c5-64920fe5a4cb","role":"authenticated"}', true);
  select count(*) as s1_own_row
    from public.users
   where id = '95f920d7-e480-0873-46c5-64920fe5a4cb';
rollback;


-- ───────────────────────────────────────────────────────────────────────────
-- S2 — a rider reads another rider's row                        Expected: 0
--     Same policy; the other id fails `id = auth.uid()` and is not admin.
--     Measured 2026-11-26: 0  (no trip and no offer links the two accounts)
-- ───────────────────────────────────────────────────────────────────────────
begin;
  set local role authenticated;
  select set_config('request.jwt.claims',
    '{"sub":"95f920d7-e480-0873-46c5-64920fe5a4cb","role":"authenticated"}', true);
  select count(*) as s2_other_row
    from public.users
   where id = '827840aa-385d-aed3-0954-7e095687ca8e';
rollback;


-- ───────────────────────────────────────────────────────────────────────────
-- S3 — a rider reads captain_profiles                           Expected: 0
--     Policies allow three arms: own row, admin, "a captain I have an open
--     offer from", "a captain on a trip I rode". rider-test has neither an
--     offer nor a trip, so every arm is false.
--     Measured 2026-11-26: 0
-- ───────────────────────────────────────────────────────────────────────────
begin;
  set local role authenticated;
  select set_config('request.jwt.claims',
    '{"sub":"95f920d7-e480-0873-46c5-64920fe5a4cb","role":"authenticated"}', true);
  select count(*) as s3_captain_profiles_visible
    from public.captain_profiles;
rollback;


-- ───────────────────────────────────────────────────────────────────────────
-- S4 — a captain reads a rider's profile row                    Expected: 0
--     `trip counterpart user` only unlocks a captain the rider actually rode
--     with; with no trips there is no counterpart.
--     Measured 2026-11-26: 0
-- ───────────────────────────────────────────────────────────────────────────
begin;
  set local role authenticated;
  select set_config('request.jwt.claims',
    '{"sub":"827840aa-385d-aed3-0954-7e095687ca8e","role":"authenticated"}', true);
  select count(*) as s4_rider_row
    from public.users
   where id = '95f920d7-e480-0873-46c5-64920fe5a4cb';
rollback;


-- ───────────────────────────────────────────────────────────────────────────
-- S5 — a captain reads their own profile                        Expected: 1
--     Measured 2026-11-26: 1
-- ───────────────────────────────────────────────────────────────────────────
begin;
  set local role authenticated;
  select set_config('request.jwt.claims',
    '{"sub":"827840aa-385d-aed3-0954-7e095687ca8e","role":"authenticated"}', true);
  select count(*) as s5_own_profile
    from public.captain_profiles
   where user_id = '827840aa-385d-aed3-0954-7e095687ca8e';
rollback;


-- ───────────────────────────────────────────────────────────────────────────
-- S6 — an admin reads every user                               Expected: 5
--     Policy: users."read own user" → … or is_admin()
--     Measured 2026-11-26: 5  (admin, captain, rider, parent, matron)
-- ───────────────────────────────────────────────────────────────────────────
begin;
  set local role authenticated;
  select set_config('request.jwt.claims',
    '{"sub":"0bb28d5f-04e0-f378-f7e2-9ca81483af4e","role":"authenticated"}', true);
  select count(*) as s6_all_users from public.users;
rollback;


-- ───────────────────────────────────────────────────────────────────────────
-- S7 — a parent reads their own children                       Expected: 2
--     Policy: students."guardians read their students" → guardian_id = auth.uid()
--             or is_admin() or (captain of a route at that school)
--     Measured 2026-11-26: 2
-- ───────────────────────────────────────────────────────────────────────────
begin;
  set local role authenticated;
  select set_config('request.jwt.claims',
    '{"sub":"ca808d49-ada1-7583-af72-5535ea9cc6fa","role":"authenticated"}', true);
  select count(*) as s7_own_children
    from public.students
   where guardian_id = 'ca808d49-ada1-7583-af72-5535ea9cc6fa';
rollback;


-- ───────────────────────────────────────────────────────────────────────────
-- S8 — a parent reads another parent's children                Expected: 0
--     Measured 2026-11-26: 0
-- ───────────────────────────────────────────────────────────────────────────
begin;
  set local role authenticated;
  select set_config('request.jwt.claims',
    '{"sub":"ca808d49-ada1-7583-af72-5535ea9cc6fa","role":"authenticated"}', true);
  select count(*) as s8_other_children
    from public.students
   where guardian_id = '95f920d7-e480-0873-46c5-64920fe5a4cb';
rollback;


-- ───────────────────────────────────────────────────────────────────────────
-- S9 — a captain reads absence reports of their own line's students
--                                                            Expected: 0
--     Policy: absence_select_captain → student_id in (students joined to
--     school_subscriptions where captain_id = auth.uid()). captain-test has no
--     accepted school line, so the set is empty.
--
--     ⚠ S9 must be run with a row present, otherwise "0" proves nothing about
--     the policy. The block inserts one absence report as the parent (through
--     RLS, which is itself the `absence_insert_parent` check), then counts as
--     the captain, then rolls the whole thing back.
--     Measured 2026-11-26: 0 captain_sees, with 1 row existing (S7b = 1)
-- ───────────────────────────────────────────────────────────────────────────
begin;
  -- fixture: the parent reports an absence for their own child
  set local role authenticated;
  select set_config('request.jwt.claims',
    '{"sub":"ca808d49-ada1-7583-af72-5535ea9cc6fa","role":"authenticated"}', true);
  insert into public.absence_reports (student_id, guardian_id, date, reason)
  values ('4d7a6165-dbff-40b2-a2de-307d8c0a742d',
          'ca808d49-ada1-7583-af72-5535ea9cc6fa', current_date, 'sick');

  -- the captain tries to read it
  select set_config('request.jwt.claims',
    '{"sub":"827840aa-385d-aed3-0954-7e095687ca8e","role":"authenticated"}', true);
  select count(*) as s9_captain_sees from public.absence_reports;
rollback;


-- ───────────────────────────────────────────────────────────────────────────
-- S9b — control for S9: the same row, read by the parent       Expected: 1
--     Measured 2026-11-26: 1
-- ───────────────────────────────────────────────────────────────────────────
begin;
  set local role authenticated;
  select set_config('request.jwt.claims',
    '{"sub":"ca808d49-ada1-7583-af72-5535ea9cc6fa","role":"authenticated"}', true);
  insert into public.absence_reports (student_id, guardian_id, date, reason)
  values ('4d7a6165-dbff-40b2-a2de-307d8c0a742d',
          'ca808d49-ada1-7583-af72-5535ea9cc6fa', current_date, 'sick');
  select count(*) as s9b_parent_sees from public.absence_reports;
rollback;


-- ───────────────────────────────────────────────────────────────────────────
-- S10 — an ordinary rider reads absence reports                Expected: 0
--     Same fixture as S9; `absence_reports_guardian` is guardian_id = auth.uid()
--     or admin, and rider-test is neither.
--     Measured 2026-11-26: 0 rider_sees, with 1 row existing
-- ───────────────────────────────────────────────────────────────────────────
begin;
  set local role authenticated;
  select set_config('request.jwt.claims',
    '{"sub":"ca808d49-ada1-7583-af72-5535ea9cc6fa","role":"authenticated"}', true);
  insert into public.absence_reports (student_id, guardian_id, date, reason)
  values ('4d7a6165-dbff-40b2-a2de-307d8c0a742d',
          'ca808d49-ada1-7583-af72-5535ea9cc6fa', current_date, 'sick');

  select set_config('request.jwt.claims',
    '{"sub":"95f920d7-e480-0873-46c5-64920fe5a4cb","role":"authenticated"}', true);
  select count(*) as s10_rider_sees from public.absence_reports;
rollback;


-- ───────────────────────────────────────────────────────────────────────────
-- S11 — a user raises their own SOS alert                      Expected: 1 row
--     Policy: "users raise their own alerts" → user_id = auth.uid() and
--     status = 'open'. This is the write added to `triggerSos` in Part E so the
--     admin /emergency queue can actually see an SOS.
--     Measured 2026-11-26: inserted (status = open)
-- ───────────────────────────────────────────────────────────────────────────
begin;
  set local role authenticated;
  select set_config('request.jwt.claims',
    '{"sub":"95f920d7-e480-0873-46c5-64920fe5a4cb","role":"authenticated"}', true);
  insert into public.emergency_alerts (user_id, kind, status)
  values ('95f920d7-e480-0873-46c5-64920fe5a4cb', 'sos', 'open')
  returning status;
rollback;


-- ───────────────────────────────────────────────────────────────────────────
-- S12 — a user raises an alert in someone else's name         Expected: 42501
--     Same policy, opposite direction: `with check (user_id = auth.uid())`.
--     Measured 2026-11-26: ERROR 42501 new row violates row-level security
--     policy for table "emergency_alerts"
-- ───────────────────────────────────────────────────────────────────────────
begin;
  set local role authenticated;
  select set_config('request.jwt.claims',
    '{"sub":"95f920d7-e480-0873-46c5-64920fe5a4cb","role":"authenticated"}', true);
  insert into public.emergency_alerts (user_id, kind, status)
  values ('827840aa-385d-aed3-0954-7e095687ca8e', 'sos', 'open')
  returning status;
rollback;
