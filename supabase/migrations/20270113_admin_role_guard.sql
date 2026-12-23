-- ═══════════════════════════════════════════════════════════════════════════
-- 20270113_admin_role_guard.sql — the admin role cannot be self-granted
-- ═══════════════════════════════════════════════════════════════════════════
-- Found in the 2026-12-23 review, and it was the worst thing in it:
--
--   select public.activate_role('admin');        -- inserts user_roles 'pending'
--   select public.switch_active_role('admin');   -- accepts 'pending', writes users.role
--   select public.is_admin();                    -- true
--
-- Any signed-in account, no documents, no approval, no password. Two RPC calls
-- from a free signup to the whole admin panel.
--
-- The guard is a trigger, not an edit to those two functions, on purpose: the
-- door exists in both of them, it would exist again in the next RPC anyone
-- writes, and rewriting two long function bodies at this hour is how a rule
-- gets silently dropped. A trigger on the two tables that hold the fact holds
-- for every path, present and future.
--
-- Allowed: a caller who is already an admin (the panel granting a role), and
-- any context with no user at all — migrations, service_role, other triggers.
-- Blocked: a signed-in non-admin writing 'admin' anywhere.
-- ═══════════════════════════════════════════════════════════════════════════

create or replace function public.guard_admin_role() returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if new.role = 'admin' then
    -- auth.uid() is null for migrations, service_role and trigger-driven work.
    -- Only a real signed-in caller can be a self-granting user.
    if auth.uid() is not null and not public.is_admin() then
      raise exception 'admin role cannot be self-granted'
        using errcode = '42501',
              hint = 'ask an existing admin to grant it';
    end if;
  end if;
  return new;
end $$;

revoke all on function public.guard_admin_role() from public, anon, authenticated;

drop trigger if exists guard_admin_role_user_roles on public.user_roles;
create trigger guard_admin_role_user_roles
  before insert or update on public.user_roles
  for each row execute function public.guard_admin_role();

drop trigger if exists guard_admin_role_users on public.users;
create trigger guard_admin_role_users
  before insert or update on public.users
  for each row execute function public.guard_admin_role();
