-- Admin controls for the multi-role tables.
--
-- The admin dashboard shows each user's roles and can approve/reject pending
-- role activations. Earlier RLS only allowed users to read/insert their own
-- rows; these policies let an admin (`is_admin()`) manage them.

drop policy if exists "admin manages user_roles" on public.user_roles;
create policy "admin manages user_roles" on public.user_roles for all
  to authenticated using (is_admin()) with check (is_admin());

drop policy if exists "admin manages role_activation" on public.role_activation_requests;
create policy "admin manages role_activation" on public.role_activation_requests for all
  to authenticated using (is_admin()) with check (is_admin());

-- Admin panel can insert a profile row when an account is created. Auth account
-- creation itself stays in the `admin-create-user` edge function (service role).
drop policy if exists "admin manages users" on public.users;
create policy "admin manages users" on public.users for all
  to authenticated using (is_admin()) with check (is_admin());
