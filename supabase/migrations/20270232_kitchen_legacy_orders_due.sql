-- ═══════════════════════════════════════════════════════════════════════════
-- 20270232_kitchen_legacy_orders_due.sql — the orders from before the split
-- ═══════════════════════════════════════════════════════════════════════════
-- `20270216` added `paid_amount`/`due_amount` and backfilled the rows that
-- predate them as **paid in full**. On a scratch database there are no such
-- rows, so nothing tested that choice; on production it was wrong, and the
-- constraint that file adds refused the rows until the backfill ran, which is
-- how the wrongness surfaced at all.
--
-- The orders from before the split were cash at the door. Nobody prepaid
-- anything, so what is owed is the whole total:
--
--   `captain_collect_kitchen_cash` collects `due_amount`, and
--   `set_kitchen_order_status` can move a row out of `dispatch_stalled`, so an
--   order left at paid = total, due = 0 could be revived, delivered, and collect
--   nothing — the kitchen would never see the money.
--
-- This corrects only rows that are still stalled from before the columns
-- existed. It cannot touch an order placed after this sequence.
--
-- Verification: parsed with libpg_query and terminated. No database is touched.
-- ═══════════════════════════════════════════════════════════════════════════

update public.kitchen_orders
   set paid_amount = 0,
       due_amount  = total
 where status = 'dispatch_stalled'
   and due_amount = 0
   and paid_amount = total
   and created_at < timestamptz '2026-12-25 00:00:00+02';

comment on column public.kitchen_orders.due_amount is
  'What is still to be collected at the door: the total less what was prepaid (20270216). An order from before the split has paid 0 and the whole total due (20270232).';
