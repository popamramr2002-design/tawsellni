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
  add column if not exists items_summary text;

comment on column public.requests.items_count is
  'Kitchen deliveries: how many dishes the order carries. Null for every other kind of request.';
comment on column public.requests.items_summary is
  'Kitchen deliveries: the first two dish names, joined for the captain''s card. The full list stays on the delivery screen.';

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

  update public.requests
     set items_count = v_count,
         items_summary = v_names
   where id = new.request_id
     and variant = 'kitchen'
     and items_summary is null;

  return new;
end $$;

revoke all on function public.kitchen_request_summary() from public, anon, authenticated;

drop trigger if exists trg_kitchen_request_summary on public.kitchen_orders;
create trigger trg_kitchen_request_summary
  after update of request_id on public.kitchen_orders
  for each row
  when (new.request_id is not null)
  execute function public.kitchen_request_summary();
