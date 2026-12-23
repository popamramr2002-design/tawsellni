-- ═══════════════════════════════════════════════════════════════════════════
-- 20270109_kitchen_cook_role.sql — the `cook` enum value, and nothing else
-- ═══════════════════════════════════════════════════════════════════════════
-- One line, in a file of its own, for a reason that bites everyone once:
-- Postgres refuses to USE a new enum value in the same transaction that adds
-- it ("unsafe use of new value of enum type"). A migration file runs as one
-- transaction, so anything that mentions 'cook' — a policy, a function, an
-- insert into `user_roles` — cannot live in this file. It lives in
-- 20270110_kitchen_cook_scoping.sql, which runs after this one commits.
--
-- Guarded exactly like 20261225 did for artisan / guardian / delivery_agent, so
-- re-running it on a database that already has the value is a no-op.
-- ═══════════════════════════════════════════════════════════════════════════

do $$ begin
  alter type public.user_role add value if not exists 'cook';
exception when duplicate_object then null; end $$;
