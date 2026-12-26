-- 20270375_captain_service_switches.sql — a service a captain turned off stops
-- reaching him.
--
-- `captain_profiles.school_service_enabled` is written by `set_school_service`
-- and read by the app, and no server function reads it: the switch changed what
-- the captain saw and nothing about what was dispatched to him. A request handed
-- to someone who has switched that service off is worse than a request nobody
-- took, because the pool looks covered and the customer waits.
--
-- One row per (captain, service) rather than a column per service: services keep
-- being added, and a column per service is a migration per service. A captain
-- with no row for a service keeps today's behaviour — enabled — so this cannot
-- empty a pool for a service nobody has switched off yet.

-- `'school'` is a switch-only code, and that is deliberate. School transport is
-- a subscription row in `school_subscriptions`, not a row in `requests`, so no
-- service_types row carries that code and `nearby_captains(p_service =>
-- 'school')` asks a question with no answer. The school switch is enforced in
-- exactly one place: `accept_school_line`. If someone later adds a `school` row
-- to service_types, this switch starts meaning something broader than it does
-- today, and that is a decision, not a detail.

create table if not exists public.captain_service_switches (
  user_id      uuid not null references public.users(id) on delete cascade,
  service_code text not null,
  enabled      boolean not null default true,
  updated_at   timestamptz not null default now(),
  primary key (user_id, service_code)
);

comment on table public.captain_service_switches is
  'Per-captain, per-service switch. Absent row = enabled, so a new service is on for everyone until someone turns it off. Read by the dispatch functions and by the captain''s settings screen.';

alter table public.captain_service_switches enable row level security;

-- A captain reads and writes his own switches; the panel reads everyone's.
drop policy if exists captain_service_switches_own on public.captain_service_switches;
create policy captain_service_switches_own on public.captain_service_switches
  for all
  to authenticated
  using (user_id = auth.uid() or public.is_admin())
  with check (user_id = auth.uid() or public.is_admin());

-- ── 1. Nothing he already switched is lost ─────────────────────────────────
-- Every captain gets an explicit school row carrying the column's value, so the
-- old column and the new table agree from the first minute. Rows are only
-- inserted; a switch set after this migration is never overwritten by it.
insert into public.captain_service_switches (user_id, service_code, enabled)
select p.user_id, 'school', coalesce(p.school_service_enabled, false)
  from public.captain_profiles p
on conflict (user_id, service_code) do nothing;

-- ── 2. The one predicate every dispatcher asks ─────────────────────────────
create or replace function public.captain_service_enabled(p_user uuid, p_service text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((
    select s.enabled
      from public.captain_service_switches s
     where s.user_id = p_user
       and s.service_code = p_service
  ), true);
$$;

comment on function public.captain_service_enabled(uuid, text) is
  'Whether a captain wants work for a service. No row means yes: the table only records refusals and explicit opt-ins, so adding a service cannot silently empty its pool.';

revoke all on function public.captain_service_enabled(uuid, text) from public, anon;
grant execute on function public.captain_service_enabled(uuid, text) to authenticated;

-- ── 3. The pool asks it ────────────────────────────────────────────────────
-- A defaulted parameter keeps every existing caller working: a call with three
-- arguments asks for every service, exactly as it did before.
drop function if exists public.nearby_captains(double precision, double precision, int);

create or replace function public.nearby_captains(
  p_lat double precision,
  p_lng double precision,
  p_radius_meters int default 5000,
  p_service text default null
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
    -- A captain who turned this service off is not in its pool. Null service
    -- means the caller did not say which, and everyone available answers.
    and (p_service is null or public.captain_service_enabled(cp.user_id, p_service))
    and st_dwithin(
      cp.current_location,
      st_setsrid(st_makepoint(p_lng, p_lat), 4326)::geography,
      greatest(p_radius_meters, 1)
    )
  order by distance_meters asc
  limit 50
$$;

comment on function public.nearby_captains(double precision, double precision, int, text) is
  'Captains available right now, within p_radius_meters, nearest first (max 50). Pass p_service to leave out the captains who switched that service off; omit it to ask for everyone.';

revoke all on function public.nearby_captains(double precision, double precision, int, text) from public, anon;
grant execute on function public.nearby_captains(double precision, double precision, int, text) to authenticated;

-- ── 4. The setter writes the table, and the old column for one release ─────
-- The app still selects `school_service_enabled`, so both are written until the
-- screen reads the table alone. After that the column can be dropped in its own
-- migration, once nothing selects it.
create or replace function public.set_captain_service(p_service text, p_enabled boolean)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid := auth.uid();
begin
  if v_user is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if p_service is null or btrim(p_service) = '' then raise exception 'INVALID_SERVICE'; end if;

  insert into public.captain_service_switches (user_id, service_code, enabled, updated_at)
  values (v_user, p_service, coalesce(p_enabled, false), now())
  on conflict (user_id, service_code)
  do update set enabled = excluded.enabled, updated_at = now();

  if p_service = 'school' then
    update public.captain_profiles
       set school_service_enabled = coalesce(p_enabled, false)
     where user_id = v_user;
  end if;
end;
$$;

comment on function public.set_captain_service(text, boolean) is
  'Writes the captain''s switch for one service, and mirrors it onto captain_profiles.school_service_enabled for the release in which the app still selects that column.';

revoke all on function public.set_captain_service(text, boolean) from public, anon;
grant execute on function public.set_captain_service(text, boolean) to authenticated;

-- ── 6. The board a captain reads ───────────────────────────────────────────
-- The feed used to be a plain select from `requests`, so the only thing that
-- could have filtered it was a row-level policy — which applies to every reader
-- of the table, the panel and the cook's screens included, and fails as requests
-- vanishing for people who never touched a switch. This is one explicit call the
-- app makes, and the columns are exactly the ones the app already selected, so
-- nothing downstream changes shape.
--
-- `updated_at` rides along because the dismissal rule reads it: a request the
-- customer edits after a captain put it away comes back to him as a new offer.
create or replace function public.captain_request_feed(
  p_status text[] default null,
  p_limit int default 30,
  p_scheduled_from timestamptz default null,
  p_scheduled_to timestamptz default null
) returns setof jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_status text[] := coalesce(p_status, array['searching', 'offered']);
begin
  if v_user is null then
    raise exception 'NOT_AUTHENTICATED';
  end if;

  return query
  select jsonb_build_object(
           'id', r.id,
           'rider_id', r.rider_id,
           'service_type_id', r.service_type_id,
           'variant', r.variant,
           'pickup_lat', r.pickup_lat,
           'pickup_lng', r.pickup_lng,
           'pickup_address', r.pickup_address,
           'drop_lat', r.drop_lat,
           'drop_lng', r.drop_lng,
           'drop_address', r.drop_address,
           'stops_json', r.stops_json,
           'trip_mode', r.trip_mode,
           'notes', r.notes,
           'distance_km', r.distance_km,
           'duration_min', r.duration_min,
           'suggested_price', r.suggested_price,
           'rider_price', r.rider_price,
           'scheduled_at', r.scheduled_at,
           'status', r.status,
           'market_order_id', r.market_order_id,
           'created_at', r.created_at,
           'updated_at', r.updated_at,
           'payment_method', r.payment_method,
           'tier', r.tier,
           'safety_snapshot', r.safety_snapshot,
           'ride_pin', r.ride_pin,
           'audio_recording_url', r.audio_recording_url,
           'shared_with', r.shared_with,
           'sos_triggered_at', r.sos_triggered_at,
           'ride_pin_attempts', r.ride_pin_attempts,
           'ride_pin_locked_until', r.ride_pin_locked_until,
           'idempotency_key', r.idempotency_key,
           'service_type', jsonb_build_object('name', st.name)
         )
    from public.requests r
    join public.service_types st on st.id = r.service_type_id
   where r.status::text = any (v_status)
     -- The whole point: a captain sees no work for a service he switched off,
     -- and a service he never touched (no row) stays his, so this cannot empty
     -- a pool nobody has switched off.
     and public.captain_service_enabled(v_user, st.code)
     and (p_scheduled_from is null or r.scheduled_at >= p_scheduled_from)
     and (p_scheduled_to is null or r.scheduled_at <= p_scheduled_to)
   order by
     case when p_scheduled_from is null then r.created_at else r.scheduled_at end desc
   limit greatest(coalesce(p_limit, 30), 1);
end;
$$;

comment on function public.captain_request_feed(text[], int, timestamptz, timestamptz) is
  'The board one captain may see: searching/offered requests for the services he has not switched off, in the shape the app already reads. Pass p_scheduled_from/p_scheduled_to for the scheduled board.';

revoke all on function public.captain_request_feed(text[], int, timestamptz, timestamptz) from public, anon;
grant execute on function public.captain_request_feed(text[], int, timestamptz, timestamptz) to authenticated;

-- ── 7. The accept paths ask the same question ──────────────────────────────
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

  -- GUARD: a service this captain switched off is not his to accept. The board
  -- no longer shows it (captain_request_feed), and this is the other half: a
  -- request he could not see must not be acceptable by id, which is how a
  -- hidden request comes back — from a notification, an old card, a deep link.
  if not public.captain_service_enabled(
       auth.uid(),
       (select st.code from public.service_types st where st.id = v_request.service_type_id)
     ) then
    raise exception 'SERVICE_DISABLED'
      using hint = 'هذه الخدمة موقوفة عندك. فعّلها من الإعدادات لتصلك طلباتها.';
  end if;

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

create or replace function public.accept_school_line(p_line uuid)
returns void
language plpgsql security definer set search_path = public as $$
declare
  v_row school_subscriptions;
  v_name text;
begin
  if current_role_of(auth.uid()) <> 'captain' then
    raise exception 'captain_only' using errcode = '42501';
  end if;
  select * into v_row from school_subscriptions where id = p_line for update;
  if not found then
    raise exception 'not_found';
  end if;

  -- The school service has a switch like every other one, and this is the
  -- function that hands out school work: a captain who turned school off must
  -- not be able to claim a line, whatever screen offered him the button.
  if not public.captain_service_enabled(auth.uid(), 'school') then
    raise exception 'service_disabled'
      using hint = 'خدمة النقل المدرسي موقوفة عندك. فعّلها من الإعدادات.';
  end if;
  if v_row.captain_id is not null then
    raise exception 'already_taken';
  end if;
  if v_row.status not in ('pending', 'active') then
    raise exception 'line_closed';
  end if;
  select name into v_name from users where id = auth.uid();
  update school_subscriptions
     set captain_id = auth.uid(),
         captain_name = coalesce(v_name, 'كابتن توصّلني'),
         status = 'active',
         updated_at = now()
   where id = p_line;
end $$;

-- ── 8. The auction path ────────────────────────────────────────────────────
-- A bid is not a function: the app inserts into `offers` directly
-- (`CaptainRepository.submitOffer`). So the gate is on the table, and a trigger
-- rather than a policy because this must refuse the write, not hide the row: a
-- bid on a service he switched off is the same hole as an accept on it, one step
-- earlier, and it would reach the rider as a live offer.
create or replace function public.offers_refuse_disabled_service()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_code text;
begin
  select st.code into v_code
    from public.requests r
    join public.service_types st on st.id = r.service_type_id
   where r.id = new.request_id;

  if v_code is not null and not public.captain_service_enabled(new.captain_id, v_code) then
    raise exception 'SERVICE_DISABLED'
      using hint = 'هذه الخدمة موقوفة عندك. فعّلها من الإعدادات لتصلك طلباتها.';
  end if;
  return new;
end;
$$;

comment on function public.offers_refuse_disabled_service() is
  'Refuses a bid from a captain who switched the request''s service off. The app inserts offers directly, so the table is the only place this can be enforced.';

drop trigger if exists offers_refuse_disabled_service on public.offers;
create trigger offers_refuse_disabled_service
  before insert on public.offers
  for each row
  execute function public.offers_refuse_disabled_service();
