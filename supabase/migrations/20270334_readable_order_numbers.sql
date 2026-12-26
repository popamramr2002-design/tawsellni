-- 20270334_readable_order_numbers.sql — a customer reads an order number,
-- not a uuid.
--
-- A customer reads an order number, not a uuid.
--
-- The tracking screen printed «طلب رقم c19280b8-8b25-4bef-896c-1f3795ddf2d8»: an
-- internal id leaked onto the one screen where a person wants a short handle to
-- read to a captain or quote to support. `kitchen_orders` already had a
-- `reference` column and the cook's card already prints it; the other order
-- tables never got one, so their screens fell back to the uuid.
--
-- One sequence for every order, so «K-0007» is one order in the whole platform
-- and nobody has to ask which kind of order it is. The uuid stays where it
-- belongs: in the row, in the links, in the API.

create sequence if not exists public.order_reference_seq;

create or replace function public.set_order_reference()
returns trigger
language plpgsql
as $$
begin
  if new.reference is null or btrim(new.reference) = '' then
    new.reference := 'K-' || lpad(nextval('public.order_reference_seq')::text, 4, '0');
  end if;
  return new;
end;
$$;

comment on function public.set_order_reference() is
  'Gives every order a short readable reference («K-0007») on insert, from one sequence shared by every order table. The uuid stays the key; this is what a person reads.';

-- Market orders
alter table public.grocery_orders
  add column if not exists reference text;

-- Kitchen orders already carry one; older rows may be null.
alter table public.kitchen_orders
  add column if not exists reference text;

-- Rides, parcels and everything else that lives on `requests`.
alter table public.requests
  add column if not exists reference text;

-- Backfill, oldest first, out of ONE numbering for all three tables.
--
-- The per-table version this replaces numbered each table from 1, so a market
-- order and a ride both became «K-0001»: two orders with one number, which is
-- the opposite of what the column is for, and it would also have collided with
-- any reference kitchen_orders already carried. The numbering starts above the
-- highest reference that already exists, so nothing handed out moves.
create temp table _order_numbers as
with existing as (
  select coalesce(max(substring(reference from 3)::bigint), 0) as top
    from (
      select reference from public.grocery_orders where reference ~ '^K-[0-9]+$'
      union all select reference from public.kitchen_orders where reference ~ '^K-[0-9]+$'
      union all select reference from public.requests where reference ~ '^K-[0-9]+$'
    ) e
), all_orders as (
  select 'grocery_orders' as t, id, created_at from public.grocery_orders where reference is null or btrim(reference) = ''
  union all
  select 'kitchen_orders' as t, id, created_at from public.kitchen_orders where reference is null or btrim(reference) = ''
  union all
  select 'requests' as t, id, created_at from public.requests where reference is null or btrim(reference) = ''
), numbered as (
  select t, id, row_number() over (order by created_at, id) as n from all_orders
)
select n.t, n.id, (select top from existing) + n.n as num from numbered n;

update public.grocery_orders o
   set reference = 'K-' || lpad(x.num::text, 4, '0')
  from _order_numbers x
 where x.t = 'grocery_orders' and x.id = o.id;

update public.kitchen_orders o
   set reference = 'K-' || lpad(x.num::text, 4, '0')
  from _order_numbers x
 where x.t = 'kitchen_orders' and x.id = o.id;

update public.requests o
   set reference = 'K-' || lpad(x.num::text, 4, '0')
  from _order_numbers x
 where x.t = 'requests' and x.id = o.id;

-- A row count is not a uniqueness check. Five rows can hold three distinct
-- numbers, and this column exists to tell one order from another, so a replay
-- that produces a shared number must stop here rather than finish quietly.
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
        ) all_refs
       group by reference
      having count(*) > 1
    ) d;
  if v_dupes > 0 then
    raise exception 'order references are not unique: % value(s) shared across the order tables', v_dupes;
  end if;
end $$;

-- The backfill above used its own numbering per table, which can repeat a
-- number across tables. Move the sequence past everything that exists, then let
-- every new row come from the trigger.
select setval(
  'public.order_reference_seq',
  greatest(
    coalesce((select max(substring(reference from 3)::bigint) from public.grocery_orders where reference like 'K-%'), 0),
    coalesce((select max(substring(reference from 3)::bigint) from public.kitchen_orders where reference like 'K-%'), 0),
    coalesce((select max(substring(reference from 3)::bigint) from public.requests where reference like 'K-%'), 0),
    1
  )
);

-- The temp table is dropped here rather than at commit. A migration runner that
-- runs this file statement by statement - the replay does - commits after every
-- statement, so `on commit drop` removes the table before the first update that
-- reads it, and the file then fails with `relation "_order_numbers" does not
-- exist` and leaves the three reference triggers uncreated.
drop table if exists _order_numbers;

drop trigger if exists trg_grocery_order_reference on public.grocery_orders;
create trigger trg_grocery_order_reference
  before insert on public.grocery_orders
  for each row execute function public.set_order_reference();

drop trigger if exists trg_kitchen_order_reference on public.kitchen_orders;
create trigger trg_kitchen_order_reference
  before insert on public.kitchen_orders
  for each row execute function public.set_order_reference();

drop trigger if exists trg_request_reference on public.requests;
create trigger trg_request_reference
  before insert on public.requests
  for each row execute function public.set_order_reference();
