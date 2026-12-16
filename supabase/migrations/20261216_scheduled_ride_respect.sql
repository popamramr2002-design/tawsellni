-- Tawsellni — make the server honour `requests.scheduled_at`.
--
-- Bug: a ride booked with «موعد الرحلة → لاحقًا» is inserted with
-- status = 'searching' and a future `scheduled_at`. Captains therefore see it
-- (and can accept it) immediately, defeating the schedule.
--
-- Fix:
--   * Captains only see searching/offered requests whose scheduled time has
--     arrived (or that have no schedule).
--   * captain_accept_request rejects a request whose scheduled_at is still in
--     the future.
--   * Admin overview counts only requests that are actually dispatchable now.

-- ---------- RLS: captains do not see future scheduled requests ----------
drop policy if exists "rider reads own requests" on public.requests;
create policy "rider reads own requests" on public.requests for select
  using (
    rider_id = auth.uid()
    or is_admin()
    or (
      status in ('searching', 'offered')
      and my_captain_verified()
      and (scheduled_at is null or scheduled_at <= now())
    )
    or exists (select 1 from public.offers o
               where o.request_id = public.requests.id
                 and o.captain_id = auth.uid())
  );

-- ---------- accept RPC: reject not-yet-due requests ----------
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

  -- Honour a future scheduled_at: do not let a captain accept early.
  if v_request.scheduled_at is not null and v_request.scheduled_at > now() then
    raise exception 'REQUEST_NOT_DUE'
      using detail = format('scheduled_at=%s', v_request.scheduled_at),
            hint = 'هذه الرحلة مجدولة لوقت لاحق.';
  end if;

  select female_driver_only into v_female_only
    from user_safety_settings
   where user_id = v_request.rider_id;

  if coalesce(v_female_only, false) and not coalesce(v_captain_is_female, false) then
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

-- ---------- admin overview: only dispatchable requests ----------
create or replace function public.admin_overview()
returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v jsonb;
begin
  if not is_admin() then
    raise exception 'not_admin' using errcode = '42501';
  end if;

  select jsonb_build_object(
    'riders', (select count(*) from users where role = 'rider'),
    'captains', (select count(*) from users where role = 'captain'),
    'open_requests', (select count(*) from requests
                       where status in ('searching', 'offered')
                         and (scheduled_at is null or scheduled_at <= now())),
    'active_trips', (select count(*) from trips where completed_at is null),
    'pending_docs', (select count(*) from documents where status = 'pending'),
    'open_complaints', (select count(*) from complaints where status in ('open', 'under_review')),
    'pending_topups', (select count(*) from topup_requests where status = 'pending'),
    'pending_withdrawals', (select count(*) from withdrawal_requests where status = 'pending'),
    'pending_topups_amount', (select coalesce(sum(amount), 0) from topup_requests where status = 'pending'),
    'wallet_liability', (select coalesce(sum(balance), 0) from wallets),
    'trips_completed', (select count(*) from trips where completed_at is not null),
    'gross', (select coalesce(sum(final_price), 0) from trips where completed_at is not null),
    'commission', (select coalesce(sum(commission_amount), 0) from trips where completed_at is not null),
    'distance_km', (select coalesce(sum(distance_km), 0) from trips where completed_at is not null),
    'avg_per_km', (
      select case
               when coalesce(sum(distance_km), 0) > 0
               then round(coalesce(sum(final_price), 0) / sum(distance_km), 2)
               else 0
             end
        from trips where completed_at is not null
    ),
    'topups_today', (select coalesce(sum(amount), 0) from topup_requests
                      where status = 'approved' and reviewed_at >= current_date),
    'withdrawals_today', (select coalesce(sum(amount), 0) from withdrawal_requests
                           where status = 'approved' and reviewed_at >= current_date),
    'published_posts', (select count(*) from posts where published),
    'new_comments_today', (select count(*) from post_comments where created_at >= current_date)
  ) into v;

  return v;
end $$;
