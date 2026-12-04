-- ═══════════════════════════════════════════════════════════════════════════
-- 0059 — Rider wallet debit on wallet payments + seed test rider wallet
-- ═══════════════════════════════════════════════════════════════════════════
--
-- Bug (reported, pre-flight confirmed): `complete_trip` (0057) only ever
-- deducted the platform commission from the *captain's* wallet and recorded a
-- `trip_earning` line assuming cash collection. It never touched the rider's
-- wallet, so a ride paid with `payment_method = 'wallet'` was effectively
-- free for the rider. Pre-flight also showed the test rider has no wallet row
-- at all (only the captain does).
--
-- This migration:
--   1. Re-creates `complete_trip` (copy of 0057 §5, unchanged behaviour for
--      cash/visa/vodafone/...) and ADDS, only when
--      `requests.payment_method = 'wallet'`:
--        * `wallet_not_found` if the rider has no wallet row;
--        * `insufficient_balance` if `wallets.balance < requests.rider_price`;
--        * a debit of `requests.rider_price` from the rider's wallet;
--        * an `adjustment` transaction (trip_id, note "دفع رحلة #<id>")
--          guarded by an idempotency check on (trip_id, type='adjustment',
--          user_id=rider).
--   2. Seeds the test rider's wallet with 500.00 EGP (idempotent,
--      GREATEST(existing, 500)).
--
-- The captain's commission/earning behaviour is preserved byte-for-byte.
-- Idempotent and re-runnable.

-- ── 1. complete_trip (0057 §5 + rider wallet debit) ────────────────────────
create or replace function public.complete_trip(p_trip_id uuid, p_final_price numeric default null)
returns public.trips
language plpgsql
security definer
set search_path = public
as $$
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

  insert into public.transactions (user_id, trip_id, type, amount, status, note)
  values (v_trip.captain_id, p_trip_id, 'trip_earning',
          coalesce(v_trip.final_price, 0) - v_amount, 'completed',
          'صافي أرباح الرحلة (تحصيل نقدي)');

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
      insert into public.transactions (user_id, trip_id, type, amount, status, note)
      values (v_request.rider_id, p_trip_id, 'adjustment', -v_rider_price, 'completed',
              'دفع رحلة #' || p_trip_id::text);
    end if;
  end if;

  perform public.refresh_captain_level(v_trip.captain_id);
  return v_trip;
end;
$$;

-- ── 2. seed test rider wallet (idempotent) ─────────────────────────────────
insert into public.wallets (user_id, balance, currency)
select id, 500.00, 'EGP'
  from public.users
 where id = '95f920d7-e480-0873-46c5-64920fe5a4cb'
on conflict (user_id) do update
   set balance = greatest(public.wallets.balance, excluded.balance),
       updated_at = now();

-- ── 3. privileges (signature unchanged) ────────────────────────────────────
revoke all on function public.complete_trip(uuid, numeric) from public;
grant execute on function public.complete_trip(uuid, numeric) to authenticated;

-- ── 4. verification ────────────────────────────────────────────────────────
-- select 'complete_trip debits rider on wallet' as check,
--        (select prosrc like '%wallet_not_found%' and prosrc like '%insufficient_balance%'
--                and prosrc like '%adjustment%' from pg_proc where proname='complete_trip') as ok;
-- select 'rider wallet seeded' as check,
--        exists (select 1 from public.wallets where user_id='95f920d7-e480-0873-46c5-64920fe5a4cb' and balance >= 500) as ok;
