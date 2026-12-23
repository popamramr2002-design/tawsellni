-- ═══════════════════════════════════════════════════════════════════════════
-- 20270112_security_fixes.sql — two holes found in the 2026-12-23 review
-- ═══════════════════════════════════════════════════════════════════════════
-- 1. notify_user was executable by anon. The anon key ships inside the client
--    bundle, so anyone could call it and put words in the platform's voice in
--    any user's notification list. Verified live: a probe notification landed
--    on a real rider's row from the anon role, then rolled back. The function
--    is called only from other functions and triggers, which run as the owner,
--    so revoking it from every client role changes nothing for the app.
--
-- 2. The two cook policies added by 20270110 were scoped to PUBLIC and their
--    predicate calls is_kitchen_member, which anon cannot execute. PostgreSQL
--    evaluates every permissive policy expression, so an anon query on
--    kitchen_dishes or kitchen_orders failed with 42501 instead of returning
--    rows — a regression on a table the storefront will read. Scoping the
--    policies to authenticated means anon never evaluates them and falls back
--    to the existing public policies, exactly as before 20270110.
-- ═══════════════════════════════════════════════════════════════════════════

-- ── 1. The notification RPC belongs to the server, not to the client ───────
revoke execute on function public.notify_user(uuid, text, text, text, jsonb)
  from public, anon, authenticated;

-- ── 2. Cook policies answer only for a signed-in cook ──────────────────────
drop policy if exists "a cook writes her kitchen dishes" on public.kitchen_dishes;
create policy "a cook writes her kitchen dishes" on public.kitchen_dishes
  for all
  to authenticated
  using (public.is_kitchen_member(kitchen_id) or public.is_admin())
  with check (public.is_kitchen_member(kitchen_id) or public.is_admin());

drop policy if exists "a cook reads her kitchen orders" on public.kitchen_orders;
create policy "a cook reads her kitchen orders" on public.kitchen_orders
  for select
  to authenticated
  using (public.is_kitchen_member(kitchen_id) or user_id = auth.uid() or public.is_admin());
