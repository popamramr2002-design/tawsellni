-- 20270365_market_order_reference.sql — a «محلك» order gets the same readable
-- number every other order already has.
--
-- 20270334 gave grocery orders, kitchen orders and requests a reference from one
-- shared sequence («K-0007»), so a customer reads a short handle instead of a
-- uuid. `market_orders` was missed, and its receipt printed the first eight
-- characters of an id — item 114 again, on a different table.
--
-- This adds the column, backfills it from the same sequence and continues that
-- sequence above everything that exists, then attaches the same trigger. No
-- numbering restarts: a number is unique across every order table, which is the
-- one property the column exists to have.

alter table public.market_orders
  add column if not exists reference text;

-- Backfill, oldest first, above the highest number anywhere.
with highest as (
  select coalesce(max(substring(reference from 3)::bigint), 0) as n
  from (
    select reference from public.grocery_orders where reference ~ '^K-[0-9]+$'
    union all
    select reference from public.kitchen_orders where reference ~ '^K-[0-9]+$'
    union all
    select reference from public.requests where reference ~ '^K-[0-9]+$'
    union all
    select reference from public.market_orders where reference ~ '^K-[0-9]+$'
  ) existing
),
numbered as (
  select id, row_number() over (order by created_at, id) + (select n from highest) as n
  from public.market_orders
  where reference is null
)
update public.market_orders o
set reference = 'K-' || lpad(n.n::text, 4, '0')
from numbered n
where o.id = n.id;

select setval(
  'public.order_reference_seq',
  greatest(
    coalesce((select max(substring(reference from 3)::bigint) from public.grocery_orders where reference ~ '^K-[0-9]+$'), 0),
    coalesce((select max(substring(reference from 3)::bigint) from public.kitchen_orders where reference ~ '^K-[0-9]+$'), 0),
    coalesce((select max(substring(reference from 3)::bigint) from public.requests where reference ~ '^K-[0-9]+$'), 0),
    coalesce((select max(substring(reference from 3)::bigint) from public.market_orders where reference ~ '^K-[0-9]+$'), 0),
    1
  )
);

-- A count is not a proof: this raises if any number is shared by two rows
-- anywhere, and the migration does not finish if it does.
do $$
declare
  v_dupes integer;
begin
  select count(*) into v_dupes
  from (
    select reference
    from (
      select reference from public.grocery_orders where reference is not null
      union all
      select reference from public.kitchen_orders where reference is not null
      union all
      select reference from public.requests where reference is not null
      union all
      select reference from public.market_orders where reference is not null
    ) all_refs
    group by reference
    having count(*) > 1
  ) shared;

  if v_dupes > 0 then
    raise exception 'order references are not unique: % shared numbers', v_dupes;
  end if;
end $$;

drop trigger if exists trg_market_order_reference on public.market_orders;
create trigger trg_market_order_reference
  before insert on public.market_orders
  for each row execute function public.set_order_reference();
