-- ═══════════════════════════════════════════════════════════════════════════
-- 20270129_kitchen_card_service_fee.sql — the customer can see the fee charged
-- ═══════════════════════════════════════════════════════════════════════════
-- `place_kitchen_order` has always charged `kitchens.service_fee`:
--
--     v_total := v_subtotal + v_kitchen.delivery_fee + v_kitchen.service_fee - v_discount;
--
-- and `kitchen_cards`, the only customer-facing projection of `kitchens`, never
-- exposed the column. So the app could not print the fee, its own total was
-- 3 ج.م lighter than the order it became, and a cook read two lines that did not
-- add up to the number under them.
--
-- THIS FILE MUST BE APPLIED BEFORE the client that selects `service_fee` is
-- deployed: PostgREST answers an unknown column with an error, so the client
-- would lose the whole kitchen list rather than one line. The client change is
-- held until this is applied and confirmed.
--
-- Nothing else about the view changes: still active kitchens only, still without
-- phone, commission, the application link or the pickup table.
--
-- ── why drop and create, not create or replace ─────────────────────────────
-- Two reasons, both measured on this database at 04:19 Cairo:
--
--   1. `create or replace view` can only ADD columns at the end. This file puts
--      service_fee after delivery_fee, and the replace failed with
--      "cannot change name of view column prep_minutes to service_fee".
--   2. `create or replace view` does not restate reloptions. kitchen_cards was
--      flipped to security_invoker by 20270124, and a view created without the
--      option runs as its owner and ignores RLS on kitchens. Dropping and
--      creating it here, the option has to be written out, or the flip is lost
--      and anon reads every kitchen, including ones that are not active.
--
-- Nothing depends on this view except its own rewrite rule and row type.
-- ═══════════════════════════════════════════════════════════════════════════

drop view if exists public.kitchen_cards;

create view public.kitchen_cards
with (security_invoker = true) as
select
  k.id,
  k.name,
  k.area,
  k.city,
  k.description,
  k.cover_url,
  k.photo_urls,
  k.is_open,
  k.min_order,
  k.delivery_fee,
  k.service_fee,
  k.prep_minutes,
  k.sort_order,
  k.created_at
from public.kitchens k
where k.status = 'active';

grant select on public.kitchen_cards to anon, authenticated;
