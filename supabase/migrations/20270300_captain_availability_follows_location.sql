-- 20270300 — a captain is available only while his position is arriving.
--
-- His rule, in his words (24 Dec, 21:22): «طول ما الموقع مش مفعل للمستخدم يعتبر
-- غير متاح.» Location off means unavailable, immediately and without exception;
-- location on but the app stopped sending means unavailable after a short window,
-- and available again the moment a position arrives. «متاح» is not a button he
-- presses: availability is a live position, not a switch.
--
-- Why it is written now. On 25 Dec a ride request reached a captain whose
-- `location_updated_at` was two days old, and he accepted it. Three places each
-- assumed another one enforced freshness:
--
--   * 20270102's header says "Distribution (nearbyRequests) excludes captains
--     whose last location update is older than 60 seconds". No such filter was
--     ever written: `nearby_captains` (0044) tests is_online, active,
--     docs_verified and a non-null point, and no later migration redefines it.
--   * the captain feed never calls that function — it reads `requests` straight
--     from PostgREST — and its own gate was cut back to `active, docs_verified`
--     on purpose, when a stale gate emptied the board.
--   * `captain_accept_request` tested nothing about availability at all.
--
-- And `app_settings.captain_location_validity_seconds` — seeded 60 by 20270103,
-- editable in the panel, parsed into the app — was read by nothing, in Dart or in
-- SQL. A panel number connected to nothing is the shape he objects to most, so
-- that row is now the one window: the gate at the moment of going available and
-- the expiry afterwards read the same number, and there is no second constant
-- anywhere. A missing row raises instead of guessing a default.
--
-- The number is 20270300 on purpose even though 20270301 and 20270302 already
-- exist on main: the allocator held this one for this change, and the replay runs
-- the order in `supabase/replay_order.txt`, not the order of the names — where
-- this file is listed after both of them. Neither of those two touches
-- `captain_accept_request`, `nearby_captains` or `set_captain_active`, so the
-- order is what matters and nothing is overwritten.
--
-- Verification: parsed with libpg_query (scripts/check_sql_parses.py) and
-- asserted in supabase/tests/behaviour.sql, where removing the freshness filter
-- from `nearby_captains` or the guard from `captain_accept_request` turns the
-- assertions red.

begin;

-- The seed. Data, not a default: after this the panel owns the number and the
-- accessor below refuses to invent one.
insert into public.app_settings (key, value, category)
values ('captain_location_validity_seconds', '60'::jsonb, 'dispatch')
on conflict (key) do nothing;

-- A floor for the panel, because the same number is also the app's heartbeat:
-- the app sends a position every half window, so a 30-second window means a
-- position every 15 seconds — eight hours of that is a captain's battery and his
-- data. 20270103 seeded min_value 30; this raises it to 60, so the fastest beat
-- anyone can configure is 30 seconds and the longest silence before a captain is
-- dropped is five minutes.
update public.app_settings
   set min_value = greatest(coalesce(min_value, 0), 60)
 where key = 'captain_location_validity_seconds'
   and coalesce(min_value, 0) < 60;

-- ── 1. The one window ───────────────────────────────────────────────────────
create or replace function public.captain_location_validity_seconds() returns int
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_seconds int;
begin
  select (value #>> '{}')::int into v_seconds
    from public.app_settings
   where key = 'captain_location_validity_seconds';

  if v_seconds is null or v_seconds <= 0 then
    raise exception 'CAPTAIN_LOCATION_WINDOW_MISSING'
      using detail = 'app_settings.captain_location_validity_seconds is missing or not positive',
            hint = 'Set the captain location validity in the admin panel.';
  end if;

  return v_seconds;
end $$;

comment on function public.captain_location_validity_seconds() is
  'How long a captain position counts as current, in seconds. The one window behind both the go-available gate and the expiry (20270300). Seeded 60; the panel owns it; a missing row raises rather than guessing.';

-- ── 2. The one definition of availability ───────────────────────────────────
create or replace function public.captain_availability_state(
  p_online boolean,
  p_active boolean,
  p_location_updated_at timestamptz
) returns text
language sql
stable
set search_path = public
as $$
  select case
    when not coalesce(p_online, false) or not coalesce(p_active, false) then 'off'
    when p_location_updated_at is null then 'no_location'
    when p_location_updated_at <= now() - make_interval(secs => public.captain_location_validity_seconds()) then 'stale'
    else 'available'
  end;
$$;

comment on function public.captain_availability_state(boolean, boolean, timestamptz) is
  'off | no_location | stale | available. The single definition every path uses, so a filter cannot be dropped from one of them without the others disagreeing (20270300).';

-- ── 3. What the app reads ───────────────────────────────────────────────────
create or replace function public.my_captain_availability() returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_profile captain_profiles;
  v_window  int;
begin
  if auth.uid() is null then
    raise exception 'not_authenticated';
  end if;

  v_window := public.captain_location_validity_seconds();

  select * into v_profile from public.captain_profiles where user_id = auth.uid();
  if v_profile.user_id is null then
    return jsonb_build_object(
      'state', 'off',
      'validity_seconds', v_window,
      'seconds_since_position', null,
      'is_online', false,
      'active', false
    );
  end if;

  return jsonb_build_object(
    'state', public.captain_availability_state(v_profile.is_online, v_profile.active, v_profile.location_updated_at),
    'validity_seconds', v_window,
    'seconds_since_position', case when v_profile.location_updated_at is null then null
                                   else floor(extract(epoch from (now() - v_profile.location_updated_at)))::int end,
    'is_online', coalesce(v_profile.is_online, false),
    'active', coalesce(v_profile.active, false)
  );
end $$;

comment on function public.my_captain_availability() is
  'The calling captain''s availability as the server defines it, with the window it was measured against. The app shows this instead of reading its own switch, so «متاح» means a live position (20270300).';

-- ── 4. The gate at the moment of going available ────────────────────────────
--
-- One call, one transaction: the position he has right now goes in with the
-- switch, so a captain cannot be marked available on a position he no longer
-- has, and a captain whose position stopped is told which of the two it is.
-- The old one-argument signature is dropped rather than left beside this one:
-- two overloads of one name is how PostgREST picks the wrong body.
drop function if exists public.set_captain_active(boolean);

create or replace function public.set_captain_active(
  p_active boolean,
  p_lat double precision default null,
  p_lng double precision default null
) returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_vehicle uuid;
  v_window  int;
  v_at      timestamptz;
begin
  if p_active and not public.my_captain_verified() then
    raise exception 'DOCS_NOT_APPROVED';
  end if;

  insert into public.captain_profiles (user_id)
  values (auth.uid())
  on conflict (user_id) do nothing;

  -- The position is checked before the vehicle, because his rule is the first
  -- one: no location, no readiness, whatever else is or is not in order.
  if p_active then
    -- The position that comes with the switch. Absent, the row's own stamp is
    -- judged; either way the answer is the same rule.
    if p_lat is not null and p_lng is not null then
      if p_lat < -90 or p_lat > 90 or p_lng < -180 or p_lng > 180 then
        raise exception 'invalid_location';
      end if;
      update public.captain_profiles
         set current_lat = p_lat,
             current_lng = p_lng,
             location_updated_at = now(),
             availability_notified_at = null
       where user_id = auth.uid();
    end if;

    select location_updated_at into v_at
      from public.captain_profiles where user_id = auth.uid();

    v_window := public.captain_location_validity_seconds();

    if v_at is null then
      raise exception 'LOCATION_MISSING'
        using detail = format('window_seconds=%s', v_window),
              hint = 'Turn location on and let the app use it, then try again.';
    end if;

    if v_at <= now() - make_interval(secs => v_window) then
      raise exception 'LOCATION_STALE'
        using detail = format('location_updated_at=%s window_seconds=%s', v_at, v_window),
              hint = 'Open the app again so it starts sending your position.';
    end if;

    select id into v_vehicle
      from public.vehicles
     where captain_id = auth.uid() and verified
     order by is_active desc, created_at asc
     limit 1;
    if v_vehicle is null then
      raise exception 'VEHICLE_NOT_APPROVED';
    end if;
    update public.vehicles
       set is_active = false
     where captain_id = auth.uid()
       and is_active
       and not verified;
    if not exists (
      select 1 from public.vehicles
       where captain_id = auth.uid() and is_active and verified
    ) then
      update public.vehicles set is_active = (id = v_vehicle)
       where captain_id = auth.uid();
    end if;
  end if;

  update public.captain_profiles
     set active = p_active,
         is_online = p_active,
         availability_notified_at = case when p_active then availability_notified_at else null end
   where user_id = auth.uid();
end $$;

comment on function public.set_captain_active(boolean, double precision, double precision) is
  'Goes available or off. Going available requires a position: the one passed here is stamped in the same transaction, otherwise the stored stamp must still be inside captain_location_validity_seconds. Refuses with LOCATION_MISSING / LOCATION_STALE (20270300).';

revoke all on function public.set_captain_active(boolean, double precision, double precision) from public, anon;
grant execute on function public.set_captain_active(boolean, double precision, double precision) to authenticated;

-- A position arriving is what brings him back, so it also clears the lapse
-- marker: the next time his position stops is a new lapse and gets its own
-- notification, and a phone that keeps sending is never told anything.
create or replace function public.captain_set_location(
  p_lat double precision,
  p_lng double precision,
  p_online boolean default true
) returns void
language plpgsql security definer set search_path = public, extensions as $$
begin
  if auth.uid() is null then
    raise exception 'not_authenticated';
  end if;
  if p_lat is null or p_lng is null or p_lat < -90 or p_lat > 90 or p_lng < -180 or p_lng > 180 then
    raise exception 'invalid_location';
  end if;

  update public.captain_profiles
     set current_lat = p_lat,
         current_lng = p_lng,
         is_online = coalesce(p_online, true),
         location_updated_at = now(),
         availability_notified_at = null
   where user_id = auth.uid();

  if not found then
    raise exception 'captain_profile_missing';
  end if;
end $$;

grant execute on function public.captain_set_location(double precision, double precision, boolean) to authenticated;

-- ── 5. The column that makes "one notification per lapse" possible ──────────
alter table public.captain_profiles
  add column if not exists availability_notified_at timestamptz;

comment on column public.captain_profiles.availability_notified_at is
  'When the captain was last told his position stopped. Null means not told for this lapse; a position arriving clears it (20270300).';

-- ── 6. Distribution: the filter the comment promised ────────────────────────
create or replace function public.nearby_captains(
  p_lat double precision,
  p_lng double precision,
  p_radius_meters int default 5000
) returns table (captain_id uuid, distance_meters double precision)
language sql stable security definer set search_path = public, extensions as $$
  select
    cp.user_id,
    st_distance(
      cp.current_location,
      st_setsrid(st_makepoint(p_lng, p_lat), 4326)::geography
    ) as distance_meters
  from public.captain_profiles cp
  where public.captain_availability_state(cp.is_online, cp.active, cp.location_updated_at) = 'available'
    and cp.docs_verified = true
    and cp.current_location is not null
    and st_dwithin(
      cp.current_location,
      st_setsrid(st_makepoint(p_lng, p_lat), 4326)::geography,
      greatest(p_radius_meters, 1)
    )
  order by distance_meters asc
  limit 50
$$;

comment on function public.nearby_captains(double precision, double precision, int) is
  'Captains who are available right now — online, active, docs-verified, and with a position inside captain_location_validity_seconds — within p_radius_meters, nearest first (max 50). 20270300 replaced the is_online/active pair with the one availability definition.';

revoke all on function public.nearby_captains(double precision, double precision, int) from public, anon;
grant execute on function public.nearby_captains(double precision, double precision, int) to authenticated;

-- The same predicate, in the function that says who may receive work. It had
-- its own copy of "is_online and active"; one definition is the point.
create or replace function public.is_eligible_captain(p_user uuid)
 returns boolean
 language sql
 stable security definer
 set search_path to 'public', 'pg_temp'
as $function$
  select public.is_captain_visible(p_user)
     and coalesce((
       select public.captain_availability_state(cp.is_online, cp.active, cp.location_updated_at) = 'available'
         from public.captain_profiles cp
        where cp.user_id = p_user
     ), false);
$function$;

-- The panel's captain list showed a ghost as online; it now shows availability.
create or replace function public.admin_captains_without_class()
returns table (user_id uuid, full_name text, phone text, is_online boolean, has_vehicle boolean, classes_on_documents text)
language sql
stable
security definer
set search_path to 'public'
as $function$
  select c.user_id,
         coalesce(u.name, ''),
         coalesce(u.phone, ''),
         public.captain_availability_state(c.is_online, c.active, c.location_updated_at) = 'available',
         exists (select 1 from public.vehicles v where v.captain_id = c.user_id),
         coalesce((select string_agg(distinct d.vehicle_class, ',')
                     from public.documents d
                    where d.user_id = c.user_id and d.vehicle_class is not null), '')
    from public.captain_profiles c
    left join public.users u on u.id = c.user_id
   where c.vehicle_class is null
     and public.is_admin()
   order by coalesce(u.name, '');
$function$;

-- ── 7. The expiry, told once ────────────────────────────────────────────────
create or replace function public.notify_captains_whose_location_stopped() returns int
language plpgsql
security definer
set search_path = public
as $$
declare
  v_window int;
  v_count  int := 0;
  v_url    text;
  v_secret text;
  r        record;
begin
  v_window := public.captain_location_validity_seconds();

  for r in
    select user_id
      from public.captain_profiles
     where coalesce(is_online, false)
       and coalesce(active, false)
       and availability_notified_at is null
       and (location_updated_at is null
            or location_updated_at <= now() - make_interval(secs => v_window))
     for update skip locked
  loop
    insert into public.notifications (user_id, kind, title, body, payload)
    values (
      r.user_id,
      'captain_location_stopped',
      'مش متاح دلوقتي',
      'التطبيق بطّل يبعت موقعك، افتحه تاني',
      jsonb_build_object('type', 'captain_location_stopped')
    );

    update public.captain_profiles
       set availability_notified_at = now()
     where user_id = r.user_id;

    v_count := v_count + 1;
  end loop;

  if v_count = 0 then
    return 0;
  end if;

  -- The push, on the same hook and the same failing-closed rule as every other
  -- notification: no hook configured means the row is the message.
  select value #>> '{}' into v_url from public.app_settings where key = 'kitchen_dispatch_hook_url';
  if v_url is null or btrim(v_url) = '' then
    return v_count;
  end if;
  select value into v_secret from public.admin_push_secrets where key = 'PUSH_WEBHOOK_SECRET';
  if v_secret is null or btrim(v_secret) = '' then
    return v_count;
  end if;

  begin
    perform net.http_post(
      url := v_url,
      body := jsonb_build_object(
        'secret', v_secret,
        'kind', 'captain_location_stopped',
        'title', 'مش متاح دلوقتي',
        'body', 'التطبيق بطّل يبعت موقعك، افتحه تاني'
      ),
      headers := '{"Content-Type": "application/json"}'::jsonb
    );
  exception when others then
    null;
  end;

  return v_count;
end $$;

comment on function public.notify_captains_whose_location_stopped() is
  'Tells a captain once that his position stopped arriving, and stops telling him until a position arrives again (availability_notified_at). Scheduled every minute when pg_cron is installed (20270300).';

revoke all on function public.notify_captains_whose_location_stopped() from public, anon, authenticated;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule(
      'captain-location-stopped',
      '* * * * *',
      'select public.notify_captains_whose_location_stopped()'
    );
  end if;
end $$;

-- ── 8. Accept: the guard that was missing entirely ──────────────────────────
--
-- This is the body 20270275 left in place, changed in exactly one place: the
-- three availability columns in the first select and the GUARD block after the
-- status check. Everything else is the installed text character for character,
-- because a fix must not quietly undo the wallet floor, the expiry window, the
-- scheduled-ride rule or 0076's female-only expression.
CREATE OR REPLACE FUNCTION public.captain_accept_request(p_request_id uuid, p_price numeric DEFAULT NULL::numeric)
 RETURNS trips
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_request requests;
  v_trip trips;
  v_price numeric;
  v_verified boolean;
  v_captain_is_female boolean;
  v_female_only boolean;
  v_balance numeric(12,2);
  v_floor numeric(12,2);
  v_live_trip uuid;
  v_online boolean; -- GUARD
  v_active boolean; -- GUARD
  v_location_at timestamptz; -- GUARD
  v_state text; -- GUARD
begin
  select docs_verified, is_female_verified, is_online, active, location_updated_at
    into v_verified, v_captain_is_female, v_online, v_active, v_location_at
    from captain_profiles where user_id = auth.uid();
  if not coalesce(v_verified, false) then raise exception 'DOCS_NOT_APPROVED'; end if;

  insert into public.wallets (user_id, balance)
  values (auth.uid(), 0)
  on conflict (user_id) do nothing;

  select balance into v_balance
    from public.wallets where user_id = auth.uid();

  select coalesce((value #>> '{}')::numeric, -200) into v_floor
    from public.app_settings where key = 'captain_min_wallet_balance';
  v_floor := coalesce(v_floor, -200);

  if v_balance <= v_floor then
    raise exception 'WALLET_BELOW_LIMIT'
      using detail = format('balance=%s floor=%s topup_required=%s',
                            v_balance, v_floor, round(greatest(0, -v_balance), 2)),
            hint = 'Top up your wallet to receive new orders.';
  end if;

  select * into v_request from requests where id = p_request_id for update;
  if v_request.id is null then raise exception 'REQUEST_NOT_FOUND'; end if;
  if v_request.status not in ('searching', 'offered') then raise exception 'REQUEST_CLOSED'; end if;

  -- GUARD: no position, no acceptance. A request that reached a captain whose
  -- position stopped two days ago was accepted, because nothing here asked.
  -- The state comes from the same definition every other path uses, and the
  -- refusal says which of the three it is instead of a generic failure.
  -- The codes only. The sentence is a screen's job and lives in the ARB, where
  -- the rest of the copy lives and where the i18n guard can see it: a sentence
  -- raised from here reaches an English screen in Arabic and cannot be changed
  -- without a migration.
  v_state := public.captain_availability_state(v_online, v_active, v_location_at);
  if v_state = 'no_location' then
    raise exception 'LOCATION_MISSING'
      using detail = format('availability=%s window_seconds=%s', v_state, public.captain_location_validity_seconds()),
            hint = 'Turn location on and let the app use it, then accept again.';
  elsif v_state = 'stale' then
    raise exception 'LOCATION_STALE'
      using detail = format('availability=%s location_updated_at=%s window_seconds=%s',
                            v_state, v_location_at, public.captain_location_validity_seconds()),
            hint = 'Open the app again so it starts sending your position.';
  elsif v_state <> 'available' then
    raise exception 'CAPTAIN_NOT_AVAILABLE'
      using detail = format('availability=%s', v_state),
            hint = 'Press the ready control on the captain dashboard.';
  end if;
  -- END GUARD

  -- The window, read from the panel: a request older than
  -- app_settings.request_expiry_minutes is expired even if the sweep has not
  -- reached it yet (the sweep runs every request_expiry_sweep_minutes, so
  -- without this a captain could accept a dead request for up to that gap).
  if v_request.created_at < now() - make_interval(mins => coalesce(public.request_expiry_minutes(), 30)) then
    raise exception 'الطلب ده انتهت مدته — مبقاش متاح للقبول.'
      using detail = format('created_at=%s expiry_minutes=%s', v_request.created_at, public.request_expiry_minutes()),
            hint = 'الطلب بيتقفل لوحده بعد نص ساعة من نشره.';
  end if;

  -- Honour a future scheduled_at: do not let a captain accept early.
  if v_request.scheduled_at is not null and v_request.scheduled_at > now() then
    raise exception 'REQUEST_NOT_DUE'
      using detail = format('scheduled_at=%s', v_request.scheduled_at),
            hint = 'هذه الرحلة مجدولة لوقت لاحق.';
  end if;

  -- 0076: the window and her per-ride choice, read from the locked row so the
  -- answer cannot change between this check and the update below.
  v_female_only := (not coalesce(v_request.female_only_relaxed, false))
                   and public.female_only_window_active(v_request.rider_id);

  if v_female_only and not coalesce(v_captain_is_female, false) then
    raise exception 'female_driver_required'
      using hint = 'الراكبة تفضل سائقة. هذه الرحلة غير متاحة لك.',
            detail = 'FEMALE_DRIVER_ONLY';
  end if;

  -- GUARD: one live ride per captain, said in a sentence he can act on. The
  -- unique index stays the last line of defence; this is the guard he can
  -- understand, and it runs before anything is written.
  select t.id into v_live_trip
    from public.trips t
   where t.captain_id = auth.uid()
     and t.completed_at is null
     and t.status in ('accepted', 'arriving', 'arrived', 'started')
   order by t.created_at desc
   limit 1;

  if v_live_trip is not null then
    raise exception 'عندك مشوار لسه مفتوح — اقفله الأول وبعدين استقبل طلب جديد.'
      using detail = format('live_trip=%s', v_live_trip),
            hint = 'لو المشوار خلص فعلاً، اقفله من شاشة الرحلة.';
  end if;
  -- END GUARD

  v_price := coalesce(p_price, nullif(v_request.rider_price, 0), v_request.suggested_price);

  update requests set status = 'accepted' where id = p_request_id;
  update offers set status = 'rejected' where request_id = p_request_id and status = 'pending';

  insert into offers (request_id, captain_id, price, status)
  values (p_request_id, auth.uid(), v_price, 'accepted')
  on conflict (request_id, captain_id) do update set price = excluded.price, status = 'accepted';

  insert into trips (request_id, captain_id, final_price, commission_rate, distance_km, duration_min)
  values (p_request_id, auth.uid(), v_price, commission_rate_for(auth.uid()),
          v_request.distance_km, v_request.duration_min)
  returning * into v_trip;

  insert into notifications (user_id, title, body, payload)
  values (v_request.rider_id, 'تم قبول طلبك', 'كابتن في الطريق إليك',
          jsonb_build_object('trip_id', v_trip.id, 'type', 'trip_accepted'));
  return v_trip;
end $function$;

commit;
