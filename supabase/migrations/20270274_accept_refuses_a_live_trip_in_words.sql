-- Tawsellni — a captain with a live trip is told so, in words.
--
-- Found on production 25 Dec 2026: pressing «اقبل» on a fresh request while an
-- older trip was still open answered «حدث خطأ غير متوقع». The refusal was real
-- and correct — `trips_one_active_per_captain` (0057) refuses a second live
-- trip — but a unique index is not a guard a person can act on, and the app
-- maps 23505 to a code with no sentence.
--
-- The body below is the LIVE production body, taken verbatim from
-- `20270198_production_bodies_the_record_lost.sql` (which records what the
-- database actually runs) and changed in exactly two places, both marked
-- «GUARD»: one local variable and one block before anything is written.
-- Everything else — the wallet floor, the scheduled-ride window, and 0076's
-- `female_only_relaxed` + `female_only_window_active` expression — is the
-- production text, character for character, because a fix must not quietly
-- undo a rider's own choice.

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
  v_live_trip uuid; -- GUARD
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

-- The property this file exists for: the guard runs before the insert, so a
-- captain who already holds a live trip is refused with a sentence and never
-- reaches the unique index.
do $$
begin
  if position('عندك مشوار لسه مفتوح' in
              coalesce((select prosrc from pg_proc
                         where proname = 'captain_accept_request'
                           and pronamespace = 'public'::regnamespace), '')) = 0 then
    raise exception 'captain_accept_request was not replaced: the live-trip guard is missing';
  end if;
end $$;
