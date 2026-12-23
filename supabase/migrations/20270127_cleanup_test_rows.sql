-- ═══════════════════════════════════════════════════════════════════════════
-- 20270127_cleanup_test_rows.sql — remove the two rows from the end-to-end test
-- ═══════════════════════════════════════════════════════════════════════════
-- Both rows were created by an end-to-end test on the deployed build and both
-- are the operator's, not real business data. Nothing else is touched.
--
--   1. kitchen application 976a1edf…  «تجربة فحص», 01000000099, pending.
--      It proved the address-and-pin rule accepts a real submission; it does
--      not belong in the database afterwards.
--
--   2. kitchen order e9e3e73c…  مطبخ الوعد, cash, 68.00, dispatch_stalled.
--      It was dispatched into the captains' auction, so a captain could see a
--      fake job. The order is deleted; the request behind it is cancelled
--      rather than deleted, because it carries a delivery code and a cancelled
--      request is a truthful record while a deleted one is a hole.
--
-- Idempotent: every statement is keyed by id and does nothing on a second run.
-- ═══════════════════════════════════════════════════════════════════════════

-- 1. the test application
delete from public.kitchen_applications
 where id = '976a1edf-fb8a-4098-912c-d3fe356912b5';

-- 2. the fake job leaves the auction before its order disappears
update public.requests
   set status = 'cancelled', updated_at = now()
 where id = '7f21b751-227d-4042-a969-13520141129c'
   and status in ('searching', 'offered');

-- 3. the order and its dispatch record (alerts cascade from the order)
delete from public.kitchen_orders
 where id = 'e9e3e73c-dc27-4930-b545-362be567e73e';
