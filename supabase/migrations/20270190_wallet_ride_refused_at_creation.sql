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

  v_price := coalesce(new.rider_price, new.suggested_price, 0);
  if v_price <= 0 then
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
