-- 0076 — «سائقات فقط» becomes a rule the database actually keeps.
--
-- The switch, the column and the accept-time check already existed (0032, 0043,
-- 20261216), but three things were missing or broken:
--
--   1. The flag that gates matching was not trustworthy. `captain_profiles` has
--      carried a `for all` owner policy since 0002, so any captain could
--      `update captain_profiles set is_female_verified = true` — and
--      `docs_verified = true` with it — with their own token, and pass the gate.
--      A guard trigger now refuses those two columns (and the verification
--      document path) to direct client writes. RPCs that run as the owner
--      (review_gender_verification, review_documents, refresh_captain_level) are
--      untouched, and an admin is still allowed.
--   2. The preference was all-or-nothing. It gains an optional daily window
--      (`female_only_from` / `female_only_to`, in `female_only_timezone`), so a
--      rider can ask for a woman only at night and keep the wider fleet by day.
--      The window is read by the database, not by the app.
--   3. Nothing stopped a male captain from *seeing* and *bidding on* a
--      female-only request. He was rejected at accept time (0043), which left
--      the rider reading offers from captains who could never take the ride.
--      The captain's request feed and the offers insert are both filtered now.
--
-- Plus the decision the product owner made on 2026-12-22: when no female captain
-- is available the rider chooses — wait, or widen the search for this ride only.
-- `requests.female_only_relaxed` records that choice per ride, so widening one
-- ride never silently changes her preference.
--
-- Safe to re-run: every object is `if not exists` / `create or replace`.

-- ── 1. the rider's window ──────────────────────────────────────────────────
alter table public.user_safety_settings
  add column if not exists female_only_from time,
  add column if not exists female_only_to time,
  add column if not exists female_only_timezone text not null default 'Africa/Cairo';

comment on column public.user_safety_settings.female_only_from is
  'Start of the daily window «سائقات فقط» applies to. NULL = all day (the plain '
  'female_driver_only switch). A window that ends before it starts crosses midnight.';
comment on column public.user_safety_settings.female_only_to is
  'End of the daily window, exclusive. NULL with a non-NULL start means 06:00.';
comment on column public.user_safety_settings.female_only_timezone is
  'IANA zone the window is read in. The rider''s own zone, so a Cairo rider is not '
  'judged by the server''s UTC clock.';

-- ── 2. the per-ride widening ───────────────────────────────────────────────
alter table public.requests
  add column if not exists female_only_relaxed boolean not null default false;

comment on column public.requests.female_only_relaxed is
  'Set by the rider (relax_female_only) when she chose to widen *this* ride '
  'instead of waiting for a female captain. Never touches her preference.';

-- ── 3. is the window active for this rider, right now? ─────────────────────
create or replace function public.female_only_window_active(p_user uuid)
returns boolean
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_on boolean;
  v_from time;
  v_to time;
  v_tz text;
  v_now time;
begin
  if p_user is null then
    return false;
  end if;

  select female_driver_only, female_only_from, female_only_to, female_only_timezone
    into v_on, v_from, v_to, v_tz
    from public.user_safety_settings
   where user_id = p_user;

  if not coalesce(v_on, false) then
    return false;
  end if;
  if v_from is null then
    return true;
  end if;

  v_to := coalesce(v_to, time '06:00');

  v_tz := coalesce(nullif(v_tz, ''), 'Africa/Cairo');
  if not exists (select 1 from pg_timezone_names z where z.name = v_tz) then
    v_tz := 'Africa/Cairo';
  end if;
  v_now := (now() at time zone v_tz)::time;

  if v_from = v_to then
    return true;
  end if;
  if v_from < v_to then
    return v_now >= v_from and v_now < v_to;
  end if;
  return v_now >= v_from or v_now < v_to;
end $$;

comment on function public.female_only_window_active(uuid) is
  'True when the rider''s «سائقات فقط» preference is on and (if she set one) the '
  'daily window is open in her own timezone.';

revoke all on function public.female_only_window_active(uuid) from public;
grant execute on function public.female_only_window_active(uuid) to authenticated, anon;

create or replace function public.female_only_now()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select public.female_only_window_active(auth.uid());
$$;

revoke all on function public.female_only_now() from public;
grant execute on function public.female_only_now() to authenticated, anon;

-- ── 4. is this request female-only, after her per-ride choice? ─────────────
create or replace function public.female_only_effective_for_request(p_request uuid)
returns boolean
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_rider uuid;
  v_relaxed boolean;
begin
  select rider_id, female_only_relaxed
    into v_rider, v_relaxed
    from public.requests
   where id = p_request;

  if not found then
    return false;
  end if;
  if coalesce(v_relaxed, false) then
    return false;
  end if;
  return public.female_only_window_active(v_rider);
end $$;

revoke all on function public.female_only_effective_for_request(uuid) from public;
grant execute on function public.female_only_effective_for_request(uuid) to authenticated, anon;

-- ── 5. is the caller a female-verified captain? ────────────────────────────
create or replace function public.i_am_female_verified()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((select is_female_verified from public.captain_profiles where user_id = auth.uid()), false);
$$;

revoke all on function public.i_am_female_verified() from public;
grant execute on function public.i_am_female_verified() to authenticated, anon;

-- ── 6. the captain's feed stops showing her ride ───────────────────────────
drop policy if exists "rider reads own requests" on public.requests;
create policy "rider reads own requests" on public.requests for select
  using (rider_id = auth.uid() or rider_id is null
    or is_admin()
    or (status in ('searching', 'offered') and my_captain_verified()
        and (not public.female_only_effective_for_request(id)
             or public.i_am_female_verified()))
    or exists (select 1 from offers o where o.request_id = requests.id and o.captain_id = auth.uid()));

-- ── 7. and he cannot bid on it either ──────────────────────────────────────
create or replace function public.enforce_female_only_offer()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if is_admin() then
    return new;
  end if;
  if public.female_only_effective_for_request(new.request_id)
     and not public.i_am_female_verified() then
    raise exception 'female_driver_required'
      using hint = 'الراكبة تفضل سائقة. هذه الرحلة غير متاحة لك.',
            detail = 'FEMALE_DRIVER_ONLY';
  end if;
  return new;
end $$;

drop trigger if exists offers_female_only_guard on public.offers;
create trigger offers_female_only_guard
  before insert on public.offers
  for each row execute function public.enforce_female_only_offer();

-- ── 8. the accept gate keeps working, on the window and on her choice ──────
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
begin
  select docs_verified, is_female_verified
    into v_verified, v_captain_is_female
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

  if v_request.scheduled_at is not null and v_request.scheduled_at > now() then
    raise exception 'REQUEST_NOT_DUE'
      using detail = format('scheduled_at=%s', v_request.scheduled_at),
            hint = 'هذه الرحلة مجدولة لوقت لاحق.';
  end if;

  v_female_only := (not coalesce(v_request.female_only_relaxed, false))
                   and public.female_only_window_active(v_request.rider_id);

  if v_female_only and not coalesce(v_captain_is_female, false) then
    raise exception 'female_driver_required'
      using hint = 'الراكبة تفضل سائقة. هذه الرحلة غير متاحة لك.',
            detail = 'FEMALE_DRIVER_ONLY';
  end if;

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

grant execute on function public.captain_accept_request(uuid, numeric) to authenticated;

-- ── 9. the matching helper stays the single spelling of the rule ───────────
create or replace function public.eligible_captains_for_ride(
  p_rider_id uuid,
  p_ride_id uuid
) returns table (captain_id uuid)
language plpgsql stable security definer set search_path = public as $$
begin
  if public.female_only_window_active(p_rider_id) then
    return query
      select cp.user_id
        from captain_profiles cp
       where cp.is_female_verified = true
         and cp.docs_verified = true
         and cp.active = true;
  else
    return query
      select cp.user_id
        from captain_profiles cp
       where cp.docs_verified = true
         and cp.active = true;
  end if;
end $$;

-- ── 10. her way out: widen this ride, keep the preference ──────────────────
create or replace function public.relax_female_only(p_request_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_request public.requests;
begin
  select * into v_request from public.requests where id = p_request_id for update;
  if v_request.id is null then raise exception 'REQUEST_NOT_FOUND'; end if;
  if v_request.rider_id is null or v_request.rider_id <> auth.uid() then
    raise exception 'NOT_REQUEST_OWNER';
  end if;
  if v_request.status not in ('searching', 'offered') then
    raise exception 'REQUEST_CLOSED';
  end if;

  update public.requests
     set female_only_relaxed = true,
         updated_at = now()
   where id = p_request_id;
end $$;

revoke all on function public.relax_female_only(uuid) from public;
grant execute on function public.relax_female_only(uuid) to authenticated;

-- ── 11. the verification flags stop being self-service ─────────────────────
create or replace function public.guard_verification_flags()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if current_user not in ('authenticated', 'anon') then
    return new;
  end if;
  if is_admin() then
    return new;
  end if;
  if current_setting('app.gender_verification_submit', true) = 'on' then
    return new;
  end if;

  if tg_table_name = 'captain_profiles' then
    if new.is_female_verified is distinct from old.is_female_verified
       or new.female_verification_doc_url is distinct from old.female_verification_doc_url
       or new.docs_verified is distinct from old.docs_verified then
      raise exception 'VERIFICATION_FIELDS_READ_ONLY'
        using hint = 'حالة التوثيق تُراجع من الإدارة، ولا يمكن تعديلها من التطبيق.';
    end if;
  elsif tg_table_name = 'users' then
    if new.gender_verified is distinct from old.gender_verified
       or new.gender_verified_at is distinct from old.gender_verified_at then
      raise exception 'VERIFICATION_FIELDS_READ_ONLY'
        using hint = 'حالة توثيق الجنس تُراجع من الإدارة، ولا يمكن تعديلها من التطبيق.';
    end if;
  end if;

  return new;
end $$;

drop trigger if exists captain_profiles_verification_guard on public.captain_profiles;
create trigger captain_profiles_verification_guard
  before update on public.captain_profiles
  for each row execute function public.guard_verification_flags();

drop trigger if exists users_verification_guard on public.users;
create trigger users_verification_guard
  before update on public.users
  for each row execute function public.guard_verification_flags();
