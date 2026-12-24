-- الملف 04 من 07
-- حالة الطلب تتبع الرحلة: اتسلّم ولا لسه، من غير ما الكابتن يكتب في طلب المطبخ.
--
-- لو ظهر خطأ، وقف هنا وابعتلي الرسالة — متكملش.
-- الملف ده لوحده كامل، ولو شغّلته تاني مش بيعمل حاجة (idempotent).

-- 20270165_kitchen_order_follows_trip.sql — the order row follows the trip
--
-- The hole this closes: `kitchen_orders.status` never followed the captain.
-- `set_kitchen_order_status` permits `dispatching → on_the_way → delivered` only
-- for a member of the kitchen or an admin, and the captain is neither, so after
-- dispatch the order row stood still forever: her list said «في الطريق» for an
-- order that had already been eaten, and the customer's order never became
-- delivered.
--
-- The captain is not the author of a fact about the kitchen, so he does not get
-- a new permission to write that row. The trip he already drives is the fact:
-- `trips.started_at` means the food left the kitchen, `trips.completed_at` means
-- it reached the customer. This trigger mirrors those two columns onto the order,
-- and nothing else.
--
-- Three rules, in the order they matter:
--
--   1. It is not a second authority. It only ever writes states the existing
--      transition table in `set_kitchen_order_status` already permits, and when
--      a transition is not permitted it does nothing at all. No `raise` anywhere
--      in this file: a delivery must never fail because a status could not be
--      mirrored.
--   2. It is idempotent in effect. The update is guarded on the status that was
--      read (`and status = v_status`), so a trip updated twice to the same value
--      moves the order once, and an order already past the mapped state is left
--      where it is. Forward only: `delivered` never goes back to `on_the_way`.
--   3. It is kitchen-only. The same `trips` table carries rides and parcels, so
--      a trip with no `kitchen_orders` row for its request is returned untouched.
--
-- `arrived_at` is deliberately NOT mapped. Arriving at the kitchen is not the
-- food leaving it: the captain is still at her door, and a customer told «في
-- الطريق» while the food is on the counter is a customer who starts watching the
-- street. `started_at` is the moment it moves.
--
-- Verification: syntax check only. No database is touched by this repository;
-- the file is applied by the database owner after 20270161 and 20270164.

create or replace function public.kitchen_order_follow_trip()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_status text;
  v_target text;
begin
  if new.request_id is null then
    return new;
  end if;

  select status into v_status
    from public.kitchen_orders
   where request_id = new.request_id;

  if not found then
    -- A ride or a parcel: the same table, and nothing here is a kitchen order.
    return new;
  end if;

  v_target := case
    when new.completed_at is not null then 'delivered'
    when new.started_at is not null then 'on_the_way'
    else null
  end;

  if v_target is null then
    return new;
  end if;

  -- The same table `set_kitchen_order_status` enforces, restated here because a
  -- trigger writes the row directly. A state that is not reachable from where
  -- the order stands is not reachable from a trip either.
  if not (
       (v_target = 'on_the_way' and v_status in ('dispatching', 'dispatch_stalled'))
    or (v_target = 'delivered'  and v_status in ('dispatching', 'dispatch_stalled', 'on_the_way'))
  ) then
    return new;
  end if;

  begin
    update public.kitchen_orders
       set status = v_target
     where request_id = new.request_id
       -- The row as it was read. If something else moved it in between, this
       -- matches nothing and the order is left alone rather than overwritten.
       and status = v_status;
  exception when others then
    -- Deliberately swallowed: mirroring a status is never worth failing a
    -- delivery over. The trip keeps its own truth either way.
    null;
  end;

  return new;
end $$;

revoke all on function public.kitchen_order_follow_trip() from public, anon, authenticated;

drop trigger if exists trg_kitchen_order_follow_trip on public.trips;
create trigger trg_kitchen_order_follow_trip
  after insert or update of arrived_at, started_at, completed_at
  on public.trips
  for each row
  execute function public.kitchen_order_follow_trip();
