-- 20270252_kitchen_deposit_claim_status.sql — a transfer is claimed, never paid
--
-- Numbered 20270252, after `20270251_kitchens_service_is_food.sql`. Numbers in
-- this repo are taken within minutes: 249 was withdrawn, 250 is the kitchen
-- agent's self-serve door, 251 is the service-kind fix, and this file has moved
-- twice already. Two migrations sharing a number is not a merge conflict: it is
-- a replay that runs one and silently drops the other, so the number is checked
-- against origin/main at the moment of the rebase, not when the file is
-- written.
--
-- ── Why ────────────────────────────────────────────────────────────────────
-- `place_kitchen_order` records `paid_amount = kitchen_deposit_for(total)` for
-- every method. For `wallet` that is true: the same transaction debits the
-- wallet. For `instapay` it is a lie — the customer has pressed «حوّلت» and the
-- money is in nobody's account until an admin looks at the screenshot. The
-- owner's rule is that money never confirms itself, so the order has to carry
-- the difference between "the prepaid part of this order" and "money we have".
--
-- `paid_amount` keeps its meaning: the prepaid *portion* of the order. This
-- column says whether that portion has actually arrived.
--
--   none     nothing is prepaid online — a cash order, the whole total at the door
--   paid     the deposit is in: debited from the wallet in the same transaction
--   claimed  the customer says they transferred it, and no admin has confirmed
--
-- Only `paid` may be read as money. A receipt, a payout or a commission figure
-- that reads `paid_amount` without checking this column is reading a claim.

-- ── 1. The column ──────────────────────────────────────────────────────────
alter table public.kitchen_orders
  add column if not exists deposit_status text not null default 'none';

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'kitchen_orders_deposit_status_check'
      and conrelid = 'public.kitchen_orders'::regclass
  ) then
    alter table public.kitchen_orders
      add constraint kitchen_orders_deposit_status_check
      check (deposit_status in ('none', 'paid', 'claimed'));
  end if;
end $$;

comment on column public.kitchen_orders.deposit_status is
  'Whether the prepaid part has arrived: none (cash order), paid (wallet debit, same transaction), claimed (customer says they transferred it; no admin has confirmed). Only paid may be read as money.';

-- Existing rows: a wallet order was debited when it was placed, so its deposit
-- is in. Everything else prepaid nothing, and saying otherwise would invent
-- money that was never collected.
update public.kitchen_orders
   set deposit_status = case when payment_method = 'wallet' then 'paid' else 'none' end
 where deposit_status = 'none';

-- ── 2. Every writer, not only the one that exists today ────────────────────
-- The status is derived from the method, so it is derived in one place. A
-- A trigger rather than a line inside `place_kitchen_order`, and the reason is
-- the whole point: that function is replaced by later migrations routinely —
-- five times in the last month — and a rule that lives in a function body is a
-- rule that disappears the next time somebody re-creates it, silently, with no
-- failing test to say so. A BEFORE trigger holds for every insert, including
-- the order paths that do not exist yet. If you are reading this and wondering
-- why it is not in the function: this paragraph is why.
create or replace function public.kitchen_order_deposit_status()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  new.deposit_status := case new.payment_method
    when 'wallet' then 'paid'
    when 'instapay' then 'claimed'
    else 'none'
  end;

  -- A cash order pays nothing at the tap. `place_kitchen_order` writes the
  -- deposit into `paid_amount` for every method, so a cash row claimed 20 of
  -- the total was received while the captain collects only the remainder —
  -- the kitchen short by the deposit on every cash order, and the row saying
  -- otherwise. Nothing prepaid means nothing paid: the whole total is due at
  -- the door.
  if new.payment_method = 'cash' then
    new.paid_amount := 0;
    new.due_amount := new.total;
    new.due_method := 'cash';
  end if;
  return new;
end $function$;

revoke all on function public.kitchen_order_deposit_status() from public, anon;

drop trigger if exists kitchen_orders_deposit_status on public.kitchen_orders;
create trigger kitchen_orders_deposit_status
  before insert on public.kitchen_orders
  for each row execute function public.kitchen_order_deposit_status();

-- ── 3. The panel's rows become readable by the app ─────────────────────────
-- The app cannot price a deposit it cannot read. `get_public_settings` returns
-- rows where `is_public` is true, and the three deposit rows were seeded
-- without it — so the checkout would have had to invent the percentage, which
-- is the defect this whole morning was about. The rows already exist in
-- production (20270230); this only publishes them.
update public.app_settings
   set value = value, is_public = true, updated_at = now()
 where key in ('kitchen_deposit_percent', 'kitchen_deposit_min', 'kitchen_deposit_max')
   and is_public is distinct from true;

-- The destination the customer transfers to. Public by nature: the person who
-- has to send the money is the person who has to read the address.
update public.app_settings
   set value = value, is_public = true, updated_at = now()
 where key = 'payments'
   and is_public is distinct from true;

-- ── 4. The placeholder destination stays until the screens can hide it ─────
-- 0021 seeded `instapay_address` as 'platform@instapay' so the panel had
-- something to show. It is a destination nobody receives money at, and it must
-- go — but not before every screen that prints it can hide itself instead:
-- the wallet top-up screen reads the same row, and blanking it there today
-- leaves a customer looking at an empty address with a button under it.
-- It goes in the commit that hides the option, which is the next piece.
