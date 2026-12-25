-- A wallet-paid ride pays the captain. A cash ride does not, and now says so.
--
-- The user's own arithmetic: balance -90, a 50-pound trip paid by wallet, 10%
-- commission → -90 + 50 - 5 = -45. So a wallet trip credits the captain the fare
-- and debits the commission, both real movements. On a cash trip he already has
-- the money in his hand, so nothing is credited — the `trip_earning` row records
-- what he collected and carries `affects_balance = false`.
--
-- Nothing else in `complete_trip` changes: the wallet validation before any
-- write, the lock, the idempotency guard on the commission row, and the rider's
-- debit all stay exactly as they were.

CREATE OR REPLACE FUNCTION public.complete_trip(p_trip_id uuid, p_final_price numeric DEFAULT NULL::numeric)
 RETURNS trips
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_trip public.trips;
  v_request public.requests;
  v_rate numeric;
  v_amount numeric;
  v_wallet public.wallets;
  v_rider_wallet public.wallets;
  v_rider_price numeric;
begin
  select * into v_trip from public.trips where id = p_trip_id for update;
  if v_trip.id is null then
    raise exception 'TRIP_NOT_FOUND';
  end if;
  if v_trip.captain_id <> auth.uid() and not public.is_admin() then
    raise exception 'NOT_ALLOWED';
  end if;

  -- request row carries payment_method + rider_id + rider_price
  select * into v_request from public.requests where id = v_trip.request_id for update;

  -- Idempotent: charge once, however many times the client retries. Keyed on
  -- the ledger, not on `status`, so a trip the rider confirmed first (which
  -- jumps straight to completed) is still charged exactly once.
  if exists (
    select 1 from public.transactions
     where trip_id = p_trip_id and type = 'commission'
  ) then
    return v_trip;
  end if;

  -- Rule 5: the ride must have been delivered (and therefore started).
  if v_trip.started_at is null then
    raise exception 'TRIP_NOT_STARTED';
  end if;
  if v_trip.completed_at is null then
    raise exception 'TRIP_NOT_DELIVERED';
  end if;

  -- 0059: validate the rider's wallet BEFORE any write, so an insufficient
  -- balance or a missing wallet aborts the whole completion atomically.
  if coalesce(v_request.payment_method, 'cash') = 'wallet' then
    if not exists (
      select 1 from public.wallets where user_id = v_request.rider_id
    ) then
      raise exception 'wallet_not_found: %', v_request.rider_id;
    end if;
    v_rider_price := coalesce(v_request.rider_price, v_trip.final_price, 0);
    select * into v_rider_wallet
      from public.wallets where user_id = v_request.rider_id for update;
    if v_rider_wallet.balance < v_rider_price then
      raise exception 'insufficient_balance';
    end if;
  end if;

  v_rate := public.commission_rate_for(v_trip.captain_id);
  v_amount := round(coalesce(p_final_price, v_trip.final_price, 0) * v_rate / 100.0, 2);

  update public.trips
     set final_price = coalesce(p_final_price, final_price),
         commission_rate = v_rate,
         commission_amount = v_amount,
         status = 'completed',
         updated_at = now()
   where id = p_trip_id
  returning * into v_trip;

  update public.requests set status = 'completed' where id = v_trip.request_id;

  -- captain commission (unchanged from 0057)
  insert into public.wallets (user_id, balance) values (v_trip.captain_id, 0)
  on conflict (user_id) do nothing;
  update public.wallets set balance = balance - v_amount, updated_at = now()
   where user_id = v_trip.captain_id returning * into v_wallet;

  insert into public.transactions (user_id, trip_id, type, amount, status, note)
  values (v_trip.captain_id, p_trip_id, 'commission', -v_amount, 'completed',
          'عمولة المنصة على الرحلة');

  -- What the captain collected in his hand. The wallet is not credited, because
  -- the money never touched the platform, so this row must never be summed with
  -- the rows that did move a balance.
  insert into public.transactions (user_id, trip_id, type, amount, status, note, affects_balance)
  values (v_trip.captain_id, p_trip_id, 'trip_earning',
          coalesce(v_trip.final_price, 0) - v_amount, 'completed',
          'صافي أرباح الرحلة (تحصيل نقدي)', false);

  -- 0059: rider wallet debit (wallet payments only)
  if coalesce(v_request.payment_method, 'cash') = 'wallet' then
    v_rider_price := coalesce(v_request.rider_price, v_trip.final_price, 0);
    -- idempotent guard on (trip_id, type='adjustment', rider)
    if not exists (
      select 1 from public.transactions
       where trip_id = p_trip_id
         and type = 'adjustment'
         and user_id = v_request.rider_id
    ) then
      update public.wallets
         set balance = balance - v_rider_price, updated_at = now()
       where user_id = v_request.rider_id;
      insert into public.transactions (user_id, trip_id, type, amount, status, note, affects_balance)
      values (v_request.rider_id, p_trip_id, 'adjustment', -v_rider_price, 'completed',
              'دفع رحلة #' || p_trip_id::text, true);

      -- The rider paid the platform, so the platform owes the captain the fare.
      -- On a cash trip he already has the money and nothing is credited here;
      -- that is the only difference between the two payment methods.
      update public.wallets
         set balance = balance + v_rider_price, updated_at = now()
       where user_id = v_trip.captain_id;
      insert into public.transactions (user_id, trip_id, type, amount, status, note, affects_balance)
      values (v_trip.captain_id, p_trip_id, 'trip_payout', v_rider_price, 'completed',
              'قيمة رحلة مدفوعة بالمحفظة #' || p_trip_id::text, true);
    end if;
  end if;

  perform public.refresh_captain_level(v_trip.captain_id);
  return v_trip;
end;
$function$;
