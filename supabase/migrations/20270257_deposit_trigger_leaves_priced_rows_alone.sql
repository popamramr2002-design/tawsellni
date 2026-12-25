-- 20270257_deposit_trigger_leaves_priced_rows_alone.sql
--
-- `kitchen_order_deposit_status()` fires BEFORE INSERT on every row of
-- `kitchen_orders`, and it rewrote `paid_amount`, `due_amount` and `due_method`
-- on every cash row — including rows it did not price. A row an admin tool, a
-- test or a future path deliberately wrote as 2000 total / 1000 paid / 1000 due
-- came out 0 and 2000, projected over the captain's cap, and the cash gate
-- refused an order that was priced correctly.
--
-- The reason the rewrite exists is real: `place_kitchen_order` writes the
-- deposit into `paid_amount` for every method, so a cash row claimed part of the
-- total was received while the captain collects only the remainder, and the
-- kitchen is short the deposit on every cash order.
--
-- So the rewrite stays, narrowed to the rows it can actually see the reason for:
-- `place_kitchen_order` always sets `due_method`, and a row that carries it is a
-- row the order function priced. A row without it keeps its own amounts.
--
-- supabase/tests/behaviour.sql ASSERTION 5 is exactly that row, and it is what
-- caught this.

begin;

create or replace function public.kitchen_order_deposit_status()
returns trigger language plpgsql security definer set search_path to 'public'
as $function$
begin
  new.deposit_status := case new.payment_method
    when 'wallet' then 'paid' when 'instapay' then 'claimed' else 'none' end;

  -- Only a row the order function priced carries due_method. A row inserted by
  -- an admin tool, a test or a future path sets its own amounts, and a trigger
  -- that overwrote them would silently change money it cannot see the reason
  -- for.
  if new.payment_method = 'cash' and new.due_method is not null then
    new.paid_amount := 0;
    new.due_amount := new.total;
    new.due_method := 'cash';
  end if;
  return new;
end $function$;

comment on function public.kitchen_order_deposit_status() is
  'BEFORE INSERT on kitchen_orders: derives deposit_status from payment_method, and rewrites a cash row''s money columns only when the row carries due_method - the mark place_kitchen_order leaves. A hand-priced row keeps its amounts.';

commit;
