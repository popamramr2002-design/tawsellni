-- The captain's board says what he is carrying, before he accepts.
--
-- A kitchen order reaches a captain as a `requests` row, and the board reads
-- that row with one fixed column list. The dishes themselves are on
-- `kitchen_orders.items` and belong to the kitchen and the customer; what the
-- man on the bike needs before he presses «اقبل» is how much food he is taking
-- and roughly what it is. So it is written once, at dispatch, onto the request
-- — a column the board already reads, no join, nothing added to the cost of the
-- busiest read in the app.
--
-- A trigger rather than a rewrite of `dispatch_kitchen_order_internal`: the
-- function sets `kitchen_orders.request_id` in the same transaction that creates
-- the request, so this fires with both rows present, and it keeps covering any
-- other writer of that column without copying the function's body into a new
-- migration.

alter table public.requests
  add column if not exists items_count integer,
  add column if not exists items_summary text,
  -- The money the captain is handed at the door. The order is paid partly
  -- online (wallet or InstaPay) and the rest in cash, so a card that shows one
  -- number is ambiguous exactly where ambiguity costs him money.
  add column if not exists order_total numeric(10, 2),
  add column if not exists paid_amount numeric(10, 2),
  add column if not exists due_amount numeric(10, 2);

comment on column public.requests.items_count is
  'Kitchen deliveries: how many dishes the order carries. Null for every other kind of request.';
comment on column public.requests.items_summary is
  'Kitchen deliveries: the first two dish names, joined for the captain''s card. The full list stays on the delivery screen.';

comment on column public.requests.order_total is
  'Kitchen deliveries: what the order costs, frozen at dispatch. Null for every other kind of request.';
comment on column public.requests.paid_amount is
  'Kitchen deliveries: what the customer already paid online. The card prints this beside what the captain collects.';
comment on column public.requests.due_amount is
  'Kitchen deliveries: the cash the captain takes at the door. Zero means the order is paid in full, and the card says so instead of showing a zero to collect.';

create or replace function public.kitchen_request_summary()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_count integer := 0;
  v_names text;
begin
  -- Nothing to do unless this order is now attached to a request, and the
  -- summary is written once: a re-dispatch must not overwrite what an earlier
  -- dispatch already froze onto the row the captain may already be looking at.
  if new.request_id is null then
    return new;
  end if;

  select
    coalesce(sum(coalesce((item->>'qty')::int, 1)), 0),
    string_agg(coalesce(item->>'name', item->>'dish_name', '—'), ' و ' order by ord)
      filter (where ord <= 2)
  into v_count, v_names
  from jsonb_array_elements(coalesce(new.items, '[]'::jsonb)) with ordinality as t(item, ord);

  -- The food is written once; the money is rewritten every time it moves. A
  -- deposit taken after dispatch would otherwise leave the captain looking at a
  -- stale "paid" figure, and that is the one number on his card he acts on.
  update public.requests
     set items_count = coalesce(items_count, v_count),
         items_summary = coalesce(items_summary, v_names),
         order_total = new.total,
         paid_amount = new.paid_amount,
         due_amount = new.due_amount
   where id = new.request_id
     and variant = 'kitchen';

  return new;
end $$;

revoke all on function public.kitchen_request_summary() from public, anon, authenticated;

drop trigger if exists trg_kitchen_request_summary on public.kitchen_orders;
drop trigger if exists trg_kitchen_request_summary on public.kitchen_orders;
create trigger trg_kitchen_request_summary
  after insert or update of request_id, paid_amount, due_amount on public.kitchen_orders
  for each row
  when (new.request_id is not null)
  execute function public.kitchen_request_summary();
