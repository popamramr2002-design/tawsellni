-- A wallet ride must be refused when it is created, not when it is completed.
--
-- `complete_trip` already validates the rider's wallet under lock before any
-- write, and that guard stays. The problem is where it fires: after the captain
-- has driven and delivered, so a rider with no money gets a refusal at the last
-- step, the trip cannot close, and the captain cannot be paid. No wallet ride
-- has ever completed in production, which is why nobody saw it.
--
-- This refuses the request up front. It is a trigger rather than a client check
-- because a client check is bypassed by anyone with the API, and because the
-- balance that matters is the one in the database at the moment of insert.
create or replace function public.requests_wallet_must_cover_price()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_balance numeric;
  v_price   numeric;
begin
  if coalesce(new.payment_method, 'cash') <> 'wallet' then
    return new;
  end if;

  -- The price this ride will be charged at, decided explicitly rather than
  -- fallen back to:
  --   1. `rider_price` is what the rider was quoted and agreed, so it wins.
  --   2. `suggested_price` is the quote the app computed when the rider has not
  --      had a final number written yet — the same number, one step earlier.
  --   3. Neither: the ride has no price at all. A wallet ride with no price is a
  --      broken ride, so it is refused rather than allowed through on the
  --      strength of the completion guard.
  if new.rider_price is not null then
    v_price := new.rider_price;
  elsif new.suggested_price is not null then
    v_price := new.suggested_price;
  else
    raise exception 'ride_price_missing'
      using errcode = 'P0001',
            hint = 'A wallet ride must carry a price before it is created.';
  end if;

  if v_price < 0 then
    raise exception 'ride_price_invalid: %', v_price using errcode = 'P0001';
  end if;

  -- A zero-price ride is a free ride the platform chose to give, not one the
  -- guard should block: the balance is trivially sufficient.
  if v_price = 0 then
    return new;
  end if;

  select balance into v_balance from public.wallets where user_id = new.rider_id;
  if v_balance is null then
    raise exception 'wallet_not_found: %', new.rider_id
      using errcode = 'P0001';
  end if;

  if v_balance < v_price then
    raise exception 'insufficient_balance'
      using errcode = 'P0001',
            hint = 'The wallet balance must cover the ride price before a wallet ride is created.';
  end if;

  return new;
end;
$$;

drop trigger if exists requests_wallet_must_cover_price on public.requests;

create trigger requests_wallet_must_cover_price
  before insert on public.requests
  for each row
  execute function public.requests_wallet_must_cover_price();
