-- ============================================================================
-- supabase/SEED_TEST_USERS.sql — closes DEBT-010 (no SQL test users).
--
-- Creates four accounts in `auth.users` + `public.users` (+ the rows each role
-- needs) so the manual scenarios of VERIFICATION_CHECKLIST.md can be walked on
-- the real project:
--
--   rider-test@tawsila.local    +201000000010   role = rider
--   captain-test@tawsila.local  +201000000011   role = captain
--                                               captain_profiles: active,
--                                               docs_verified, is_female_verified
--   parent-test@tawsila.local   +201000000012   role = rider  (see note)
--                                               + 2 rows in public.students
--   admin-test@tawsila.local    +201000000013   role = admin  (only when you set app.seed_admin)
--
--   password for all of them: the one you set in app.seed_password, or a random
--   one this script generates and prints. The password is deliberately NOT in
--   this file: the repository is public, and an account is only as secret as its
--   password. The admin account is opt-in — see "How to run".
--
-- NOTE on the parent: `user_role` is enum('rider','captain','admin') — it has no
-- `parent` value (DEBT-004), and guardianship is derived from `public.students`
-- via `public.is_parent()` (0031). So the parent account is a `rider` that owns
-- two `students` rows; the two children only exist for that account.
--
-- How to run: Supabase Dashboard → SQL Editor. First set the password (or skip
-- this statement and let the script generate one):
--
--   select set_config('app.seed_password', '<a long random password>', false);
--
-- The admin account is created only when you ask for it by name:
--
--   select set_config('app.seed_admin', 'true', false);
--
-- Then paste the rest of this file and Run. A generated password is printed once
-- in the editor's output; a fixed one must never be written into this file.
-- No service_role key is involved: the SQL Editor runs as `postgres`. The script
-- is idempotent — every id is derived from the e-mail (`md5(email)::uuid`) and
-- every insert either looks the row up first or uses ON CONFLICT.
--
-- Prerequisites: migrations 0001–0039 applied (public.users.phone/status,
-- captain_profiles.is_female_verified and students all exist). Requires the
-- pgcrypto functions in `extensions` (crypt/gen_salt), which Supabase ships.
--
-- It does NOT touch admin@tawsila.local or amr.aelsamee@gmail.com.
-- ============================================================================

do $$
declare
  v_user_id   uuid;
  v_password  text := coalesce(current_setting('app.seed_password', true), '');
  v_generated boolean := false;
  v_seed_admin boolean := coalesce(current_setting('app.seed_admin', true), 'false') = 'true';
  v_school_id uuid;
  v_guardian  uuid;
  v_captain   uuid;
  r record;
begin
  if v_password = '' then
    v_password := encode(extensions.gen_random_bytes(12), 'hex');
    v_generated := true;
  elsif length(v_password) < 12 then
    raise exception 'app.seed_password is too short'
      using hint = 'use at least 12 characters, or leave it unset and let the script generate one';
  end if;

  -- -------------------------------------------------------------------------
  -- 1. The accounts: auth.users → auth.identities → public.users →
  --    user_safety_settings.
  -- -------------------------------------------------------------------------
  for r in
    select *
      from (values
        ('rider-test@tawsila.local',   '+201000000010', 'rider',   'Test Rider',   'male'),
        ('captain-test@tawsila.local', '+201000000011', 'captain', 'Test Captain', 'female'),
        ('parent-test@tawsila.local',  '+201000000012', 'rider',   'Test Parent',  'female'),
        ('admin-test@tawsila.local',   '+201000000013', 'admin',   'Test Admin',   'male')
      ) as t(email, phone, role_code, full_name, gender)
     where t.role_code <> 'admin' or v_seed_admin
  loop
    -- Reuse the row if the e-mail already exists (a previous run, or an account
    -- created by hand); otherwise mint a deterministic uuid.
    select u.id into v_user_id from auth.users u where lower(u.email) = lower(r.email) limit 1;

    if v_user_id is null then
      v_user_id := md5(r.email)::uuid;

      insert into auth.users (
        instance_id, id, aud, role, email, encrypted_password,
        email_confirmed_at, created_at, updated_at,
        raw_app_meta_data, raw_user_meta_data,
        confirmation_token, email_change, email_change_token_new, recovery_token,
        email_change_token_current, phone_change, phone_change_token,
        reauthentication_token
      ) values (
        '00000000-0000-0000-0000-000000000000', v_user_id,
        'authenticated', 'authenticated',
        r.email,
        extensions.crypt(v_password, extensions.gen_salt('bf')),
        now(), now(), now(),
        '{"provider":"email","providers":["email"]}'::jsonb,
        jsonb_build_object('full_name', r.full_name, 'test_user', true),
        '', '', '', '', '', '', '', ''
      );
    else
      -- Keep the documented password and confirmed state on a re-run.
      update auth.users
         set encrypted_password = extensions.crypt(v_password, extensions.gen_salt('bf')),
             email_confirmed_at = coalesce(email_confirmed_at, now()),
             updated_at = now()
       where id = v_user_id;
    end if;

    -- GoTrue ≥ 2.39 finds an e-mail account through auth.identities, so the row
    -- is part of "the account exists", not an optional extra.
    -- (`auth.identities.email` is a generated column derived from
    -- identity_data->>'email', so it must not be written.)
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
      'email',
      now(), now(), now()
    )
    on conflict (provider_id, provider) do nothing;

    -- public.users: phone is NOT NULL UNIQUE, status is NOT NULL ('active').
    insert into public.users (id, phone, role, name, gender, status, role_selected)
    values (v_user_id, r.phone, r.role_code::user_role, r.full_name, r.gender, 'active', true)
    on conflict (id) do update
      set phone         = excluded.phone,
          role          = excluded.role,
          name          = excluded.name,
          gender        = excluded.gender,
          status        = 'active',
          role_selected = true,
          updated_at    = now();

    -- Every real account gets its safety row (0024); the app reads it on login.
    insert into public.user_safety_settings (user_id)
    values (v_user_id)
    on conflict (user_id) do nothing;
  end loop;

  -- -------------------------------------------------------------------------
  -- 2. captain-test: a bookable female, verified captain.
  --    `active` + `docs_verified` is what eligible_captains_for_ride() filters
  --    on; `is_female_verified` is what the female-driver preference filters on.
  -- -------------------------------------------------------------------------
  select u.id into v_captain from auth.users u where u.email = 'captain-test@tawsila.local';

  insert into public.captain_profiles (
    user_id, active, docs_verified, is_female_verified, experience_years
  ) values (
    v_captain, true, true, true, 3
  )
  on conflict (user_id) do update
    set active             = true,
        docs_verified      = true,
        is_female_verified = true,
        updated_at         = now();

  -- -------------------------------------------------------------------------
  -- 3. parent-test: two children. `students.school_id` is NOT NULL, so the
  --    script keeps its own school row instead of attaching test children to a
  --    real school.
  -- -------------------------------------------------------------------------
  select u.id into v_guardian from auth.users u where u.email = 'parent-test@tawsila.local';

  select s.id into v_school_id
    from public.schools s
   where s.name = 'مدرسة اختبار — Tawsila Test'
   limit 1;

  if v_school_id is null then
    v_school_id := md5('school-test@tawsila.local')::uuid;
    insert into public.schools (id, name, area, address, lat, lng, stages, active)
    values (
      v_school_id, 'مدرسة اختبار — Tawsila Test', 'Test Area',
      'Test Address, Cairo', 30.0444, 31.2357, '["primary","preparatory"]'::jsonb, true
    )
    on conflict (id) do nothing;
  end if;

  insert into public.students (guardian_id, school_id, name, grade, gender, pickup_address)
  select v_guardian, v_school_id, s.student_name, s.grade, s.gender, 'Test Pickup, Cairo'
    from (values
      ('ابن اختبار 1', 'Grade 3', 'male'),
      ('ابنة اختبار 2', 'Grade 5', 'female')
    ) as s(student_name, grade, gender)
   where not exists (
     select 1 from public.students st
      where st.guardian_id = v_guardian and st.name = s.student_name
   );

  if not v_seed_admin then
    raise notice 'admin-test@tawsila.local was NOT created: set app.seed_admin = true first if you really want a seeded admin account.';
  end if;

  if v_generated then
    raise notice 'Generated seed password (shown once, stored nowhere): %', v_password;
  end if;
end $$;

-- ---------------------------------------------------------------------------
-- Result: the four UUIDs to copy into the test notes / Postman / app.
-- ---------------------------------------------------------------------------
select u.email,
       u.id                                   as uuid,
       pu.phone,
       pu.role::text                          as role,
       pu.status,
       pu.role_selected,
       (select count(*) from public.students s where s.guardian_id = u.id) as children,
       (select cp.docs_verified and cp.active and cp.is_female_verified
          from public.captain_profiles cp where cp.user_id = u.id)        as captain_ready,
       (select count(*) from public.user_safety_settings ss where ss.user_id = u.id) as safety_rows
  from auth.users u
  join public.users pu on pu.id = u.id
 where u.email in (
   'rider-test@tawsila.local',
   'captain-test@tawsila.local',
   'parent-test@tawsila.local',
   'admin-test@tawsila.local'
 )
 order by u.email;
