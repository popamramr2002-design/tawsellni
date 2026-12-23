-- ═══════════════════════════════════════════════════════════════════════════
-- 20270130_kitchen_cards_read_only.sql — a customer view cannot be written to
-- ═══════════════════════════════════════════════════════════════════════════
-- `kitchen_cards` arrived with the schema's default privileges: INSERT, UPDATE,
-- DELETE and TRUNCATE for anon and authenticated. Nothing exploits that today —
-- RLS on `kitchens` keeps writes admin-only, and a view is not insertable without
-- an INSTEAD OF trigger — but a view the customer reads has no business holding
-- write grants at all. The day someone adds the trigger, the grant is the hole.
--
-- SELECT only, which is all the storefront has ever needed.
-- ═══════════════════════════════════════════════════════════════════════════

revoke insert, update, delete, truncate on public.kitchen_cards from anon, authenticated;
revoke all on public.kitchen_cards from public;

grant select on public.kitchen_cards to anon, authenticated;
