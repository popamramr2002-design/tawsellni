-- ═══════════════════════════════════════════════════════════════════════════
-- 20270237_kitchen_deposit_share_type.sql — the type the split writes with
-- ═══════════════════════════════════════════════════════════════════════════
-- `20270230` wrote the cook's half of a cancelled deposit with
-- `type = 'kitchen_deposit_share'`, and that value was never added to
-- `tx_type`. So a customer cancelling **after** the kitchen accepted did not get
-- half the deposit — the function raised `invalid input value for enum tx_type`
-- and the whole cancellation rolled back. Nobody could cancel a live order.
--
-- The value is added here on its own, in its own statement: PostgreSQL will not
-- let a new enum value be used in the transaction that adds it, so this is a
-- file of its own rather than an edit to the one that needed it.
--
-- Verification: parsed with libpg_query and terminated. No database is touched.
-- ═══════════════════════════════════════════════════════════════════════════

alter type public.tx_type add value if not exists 'kitchen_deposit_share';

comment on type public.tx_type is
  'What a wallet row is for. `kitchen_deposit_share` is the cook''s half of a deposit refunded after she had accepted the order (20270230, added 20270237).';
