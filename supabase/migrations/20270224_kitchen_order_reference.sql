-- ═══════════════════════════════════════════════════════════════════════════
-- 20270212_kitchen_order_reference.sql — an order number a person can say
-- ═══════════════════════════════════════════════════════════════════════════
-- `kitchen_orders.id` is a uuid. A customer cannot read it down a phone, quote it
-- on WhatsApp, or check it against a receipt, so every conversation about an
-- order starts with «امتى الطلب؟».
--
-- The reference is a real column, written once on insert from a sequence, and
-- unique. It is not derived from the id at read time: a derivation that ever
-- changed shape would silently rewrite every old receipt, and a receipt that can
-- change after the fact is not a receipt.
--
-- Format: `K-` plus a zero-padded sequence, minimum four digits — `K-0001`,
-- `K-1370`. Four characters plus digits, no letters that sound like each other
-- in Arabic, and a shape that cannot change. The date is not in it on purpose:
-- the receipt's own timestamp already says the day, and a date in the code is a
-- format two systems have to agree on forever.
--
-- Existing orders are backfilled in `created_at` order, so the oldest order is
-- `K-0001`, and the sequence is then moved past the highest one used. A backfill
-- that did not move the sequence would hand the next order a number an old
-- receipt already holds, and the unique index would refuse the insert.
--
-- Verification: parsed with libpg_query and terminated. No database is touched.
-- ═══════════════════════════════════════════════════════════════════════════

-- ── 1. The sequence ────────────────────────────────────────────────────────
create sequence if not exists public.kitchen_order_reference_seq;

-- ── 2. The column, nullable for the length of the backfill ─────────────────
alter table public.kitchen_orders add column if not exists reference text;

-- ── 3. Backfill the orders that already exist, oldest first ────────────────
with numbered as (
  select id, row_number() over (order by created_at, id) as rn
  from public.kitchen_orders
  where reference is null
)
update public.kitchen_orders o
   set reference = 'K-' || lpad(n.rn::text, 4, '0')
  from numbered n
 where o.id = n.id;

-- ── 4. Move the sequence past the highest reference in use ─────────────────
-- `setval(seq, n, false)` makes the next `nextval` return `n`, so the argument is
-- the highest number already taken (0 when there are no orders at all).
do $$
declare
  v_max bigint;
begin
  select coalesce(max(substring(reference from 3)::bigint), 0)
    into v_max
    from public.kitchen_orders
   where reference ~ '^K-[0-9]+$';

  perform setval('public.kitchen_order_reference_seq', greatest(v_max, 1), v_max > 0);
end $$;

-- ── 5. Every order from now on gets one, and no two orders share it ────────
alter table public.kitchen_orders
  alter column reference set default 'K-' || lpad(nextval('public.kitchen_order_reference_seq')::text, 4, '0');

alter table public.kitchen_orders alter column reference set not null;

create unique index if not exists kitchen_orders_reference_key
  on public.kitchen_orders (reference);

comment on column public.kitchen_orders.reference is
  'The order number the customer reads down the phone (20270212). Written once on insert from kitchen_order_reference_seq, never recomputed, unique.';
