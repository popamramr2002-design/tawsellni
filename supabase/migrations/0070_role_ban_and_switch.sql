-- 0070_role_ban_and_switch.sql
-- Allow an admin to ban a single role (rider/captain/...) for a user while
-- keeping the rest of their roles active, optionally for a limited time.
-- Also let the app switch the active role to a role that is still pending
-- review (so the captain screen can show the "under review" state) and
-- auto-lift an expired role ban.

alter table public.user_roles
  add column if not exists blocked_until timestamptz,
  add column if not exists block_reason text;

-- Update switch_active_role: allow pending roles, block suspended (unless expired).
create or replace function public.switch_active_role(p_role public.user_role)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_status text;
  v_blocked_until timestamptz;
begin
  select status, blocked_until into v_status, v_blocked_until
    from public.user_roles
   where user_id = auth.uid() and role = p_role;

  if v_status is null then
    raise exception 'role_not_held';
  end if;

  -- Auto-lift an expired temporary ban.
  if v_status = 'suspended' and v_blocked_until is not null and v_blocked_until <= now() then
    update public.user_roles
       set status = 'approved', blocked_until = null, block_reason = null, updated_at = now()
     where user_id = auth.uid() and role = p_role;
    v_status := 'approved';
  end if;

  if v_status = 'suspended' then
    raise exception 'role_suspended';
  end if;

  if v_status not in ('approved', 'pending') then
    raise exception 'role_not_approved';
  end if;

  -- deactivate all
  update public.user_roles set active = false where user_id = auth.uid();
  -- activate selected
  update public.user_roles set active = true where user_id = auth.uid() and role = p_role;
  -- update users.role (active role)
  update public.users set role = p_role, role_selected = true where id = auth.uid();
end $$;

grant execute on function public.switch_active_role(public.user_role) to authenticated;