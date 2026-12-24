-- الملف 07 من 07
-- أرقام المطبخ لمحفظتها: طلبات الشهر، واللي لسه قيد التحصيل.
--
-- لو ظهر خطأ، وقف هنا وابعتلي الرسالة — متكملش.
-- الملف ده لوحده كامل، ولو شغّلته تاني مش بيعمل حاجة (idempotent).

-- 20270168_kitchen_order_count.sql — her own figures for her own wallet
--
-- Her wallet was showing a rider's numbers: trips, kilometres and a price per
-- kilometre, all structurally zero for a cook. The trip metrics came off in the
-- screen, but that left her with an earnings line and nothing else — and «عدد
-- الطلبات» is the first thing a cook wants to know.
--
-- Three figures, one call, in her terms:
--
--   month_orders      orders she cooked this month, excluding the ones she
--                     refused and the ones that were cancelled. A refused order
--                     is not work she did.
--   pending_orders    orders accepted and not yet collected by a captain. These
--                     are the ones whose money has not reached her wallet yet,
--                     because `20270167` pays her at `on_the_way`.
--   pending_amount    what those orders are worth to her — `subtotal`, in full,
--                     the same number the settlement will credit. Never
--                     `total`: the delivery fee and the service fee are not hers.
--
-- The month is the Cairo month, not UTC: a kitchen that cooks until two in the
-- morning must not have its late orders counted into the wrong month at 22:00 UTC
-- on the last day.
--
-- Verification: syntax check only. Applied by the database owner, after 20270107
-- (the table) and 20270167 (which defines when money reaches her).

create or replace function public.my_kitchen_figures()
returns jsonb
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  with mine as (
    select kitchen_id from public.kitchen_members where user_id = auth.uid()
  ),
  t as (
    select date_trunc('month', (now() at time zone 'Africa/Cairo')) as month_start_local
  ),
  orders as (
    select o.subtotal, o.status, o.created_at
      from public.kitchen_orders o
      join mine m on m.kitchen_id = o.kitchen_id
  )
  select jsonb_build_object(
    -- What she cooked this month. `rejected` is her own refusal and `cancelled`
    -- is not work either; both are excluded so the count means "orders I made".
    'month_orders', (
      select count(*)::integer
        from orders o, t
       where o.status not in ('rejected', 'cancelled')
         and o.created_at >= (t.month_start_local at time zone 'Africa/Cairo')
    ),
    -- Accepted and not yet in a captain's hands: the money is still coming.
    'pending_orders', (
      select count(*)::integer
        from orders o
       where o.status in ('pending', 'accepted', 'preparing', 'dispatching', 'dispatch_stalled')
    ),
    'pending_amount', (
      select coalesce(sum(o.subtotal), 0)
        from orders o
       where o.status in ('pending', 'accepted', 'preparing', 'dispatching', 'dispatch_stalled')
    )
  );
$$;

revoke all on function public.my_kitchen_figures() from public, anon;
grant execute on function public.my_kitchen_figures() to authenticated;
