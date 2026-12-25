-- ── «تاجر»: a shop owner has a door into the app ───────────────────────────
-- His words: a supermarket owner, and any other shop. The role has to exist
-- before a person can pick it, and the papers it owes are rows in
-- `role_required_documents` like every other role — none are seeded here,
-- because the operator sets them from the panel.

do $$
begin
  alter type public.user_role add value if not exists 'merchant';
exception
  when duplicate_object then null;
end $$;

comment on type public.user_role is
  'The roles a person can hold. merchant = a shop owner (supermarket or any other shop); the shop type is a column on the shop, not a role.';
