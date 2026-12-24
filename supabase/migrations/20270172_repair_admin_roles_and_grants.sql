-- ═══════════════════════════════════════════════════════════════════════════
-- 20270172_repair_admin_roles_and_grants.sql — two production breakages the
-- panel reported as PostgREST errors
-- ═══════════════════════════════════════════════════════════════════════════
-- 1. `admin_roles` answered 42P17 for every read: "infinite recursion detected
--    in policy for relation admin_roles". The write policy asked the table
--    whether the caller is an owner, and asking the table ran the policy, which
--    asked the table. The predicate moves into a security-definer function,
--    which reads the row outside RLS, so the policy no longer re-enters itself.
--
-- 2. `user_addresses` and `user_contact_numbers` existed with no grant at all,
--    not even to `authenticated`, so PostgREST answered 42501 and the address
--    book failed for everyone. The owner-only RLS policies stay; the grants let
--    the request reach them. `anon` gets SELECT only, and RLS still returns no
--    rows to a caller with no `auth.uid()` — the grant removes the permission
--    error, not the isolation.
--
-- Both statements are idempotent: re-running this file is a no-op.
-- ═══════════════════════════════════════════════════════════════════════════

create or replace function public.is_admin_owner() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.admin_roles
     where user_id = auth.uid() and scope = 'owner'
  );
$$;

comment on function public.is_admin_owner() is
  'True when the caller holds an owner row in admin_roles. Security definer so a policy on admin_roles can ask without re-entering its own RLS.';

revoke execute on function public.is_admin_owner() from anon;

drop policy if exists "owners write admin roles" on public.admin_roles;
create policy "owners write admin roles" on public.admin_roles
  for all using (public.is_admin_owner()) with check (public.is_admin_owner());

grant select on public.user_addresses to anon;
grant select on public.user_contact_numbers to anon;
grant select, insert, update, delete on public.user_addresses to authenticated;
grant select, insert, update, delete on public.user_contact_numbers to authenticated;
