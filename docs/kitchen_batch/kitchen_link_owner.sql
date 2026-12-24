-- ═══════════════════════════════════════════════════════════════════════════
-- kitchen_link_owner.sql — why «#/cook» sends him to the rider home, and the
-- one data fix that opens it.
-- ═══════════════════════════════════════════════════════════════════════════
-- Read this before running it. It is written for the Supabase SQL editor, which
-- runs as `postgres` with no signed-in user, and that changes two things:
--
--   * `auth.uid()` is null here, so `my_kitchen_status()` and `my_kitchens()`
--     answer for nobody. This file never calls them. It reads the same tables
--     they read, explicitly.
--   * `link_kitchen_member()` refuses to run here: its first line is
--     `if not is_admin()`, and `is_admin()` is `users.role = 'admin'` for
--     `auth.uid()`. With no signed-in user that is false, so it returns
--     {"error":"unauthorized"} and changes nothing.
--
-- So this file performs the same two writes that function performs, with
-- `p_make_active => false`, and nothing else:
--
--   1. `kitchen_members` (kitchen_id, user_id, role = 'owner')   — the row the
--      panel reads. `my_kitchens()` returns kitchens she is a *member* of, so
--      without this row her own panel shows the activation gate, not her orders.
--   2. `user_roles` (user_id, 'cook', active = false, status = 'approved') —
--      the role exists and is approved but is NOT made active.
--
-- What this file can never do, by construction:
--   * It never writes `public.users.role`. The active role is his to change
--     from his own account screen.
--   * It never sets `user_roles.active = true`.
--   * On a second run it changes nothing: both inserts are `on conflict do
--     nothing`, and the guard skips entirely when the link already exists.
--
-- The write is committed on its own, before any proof is printed, so a mistake
-- in the last select cannot undo the link. If section 3 errors, the link still
-- stands and only the confirmation is lost.
-- ═══════════════════════════════════════════════════════════════════════════

begin;

-- ── 1. Diagnose, read-only. Always exactly one row. ───────────────────────
-- The kitchen and the account are read independently, so a wrong name or a
-- missing account each shows up as its own null column plus a plain verdict,
-- instead of an empty result that says nothing. Both phones are shown with
-- `normalize_phone` applied, which maps 0020…, 20…, 0… and a bare 10-digit
-- number to one canonical form, so a `+20` versus `20` mismatch cannot hide.

with k as (
  select * from public.kitchens
   where name = 'مطبخ الوعد'
   order by created_at
   limit 1
), u as (
  select * from public.users
   where public.normalize_phone(phone) = '201148414661'
     and deleted_at is null
   order by created_at
   limit 1
)
select
  case
    when not exists (select 1 from k) then 'kitchen_not_found_by_name'
    when not exists (select 1 from u) then 'account_not_found_by_phone'
    when exists (
      select 1 from public.kitchen_members m
       where m.kitchen_id = (select id from k)
         and m.user_id = (select id from u)
    ) then 'already_linked'
    else 'not_linked'
  end                                     as verdict,
  (select id from k)                      as kitchen_id,
  (select name from k)                    as kitchen_name,
  (select phone from k)                   as kitchen_phone,
  (select public.normalize_phone(phone) from k)
                                          as kitchen_phone_normalized,
  (select id from u)                      as user_id,
  (select phone from u)                   as user_phone,
  (select public.normalize_phone(phone) from u)
                                          as user_phone_normalized,
  (select public.normalize_phone(k.phone) = public.normalize_phone(u.phone)
     from k, u)                           as phones_match,
  (select count(*) from public.kitchen_members m
    where m.kitchen_id = (select id from k))
                                          as member_rows_for_kitchen,
  (select count(*) from public.kitchen_members m
    where m.kitchen_id = (select id from k)
      and m.user_id = (select id from u)) as rows_linking_them,
  (select role from u)                    as users_role,
  (select jsonb_agg(jsonb_build_object(
            'role', r.role, 'active', r.active, 'status', r.status)
          order by r.role)
     from public.user_roles r
    where r.user_id = (select id from u)) as user_roles,
  (select jsonb_build_object(
            'id', a.id, 'status', a.status, 'phone', a.phone,
            'created_at', a.created_at, 'admin_note', a.admin_note)
     from public.kitchen_applications a
    where public.normalize_phone(a.phone) = (select public.normalize_phone(phone) from u)
    order by a.created_at desc
    limit 1)                              as newest_application;

-- ── 2. Link him, once ─────────────────────────────────────────────────────
-- Skipped whole if the kitchen or the account is not found, or if a row
-- already links them. The notice says which of those happened.

do $$
declare
  v_kitchen_id uuid;
  v_user_id    uuid;
  v_linked     int;
begin
  select k.id into v_kitchen_id
    from public.kitchens k
   where k.name = 'مطبخ الوعد'
   order by k.created_at
   limit 1;

  if v_kitchen_id is null then
    raise notice 'kitchen «مطبخ الوعد» not found — nothing changed';
    return;
  end if;

  select u.id into v_user_id
    from public.users u
   where public.normalize_phone(u.phone) = '201148414661'
     and u.deleted_at is null
   order by u.created_at
   limit 1;

  if v_user_id is null then
    raise notice 'no account with phone 201148414661 — nothing changed';
    return;
  end if;

  select count(*) into v_linked
    from public.kitchen_members m
   where m.kitchen_id = v_kitchen_id
     and m.user_id = v_user_id;

  if v_linked > 0 then
    raise notice 'already linked (% row) — nothing changed', v_linked;
    return;
  end if;

  insert into public.kitchen_members (kitchen_id, user_id, role)
  values (v_kitchen_id, v_user_id, 'owner')
  on conflict (kitchen_id, user_id) do nothing;

  -- The cook role exists and is approved, but is not made active: this is the
  -- `p_make_active => false` half of link_kitchen_member(). `do nothing` on a
  -- conflict, so an existing row in any state is left exactly as it is.
  insert into public.user_roles (user_id, role, active, status)
  values (v_user_id, 'cook', false, 'approved')
  on conflict (user_id, role) do nothing;

  raise notice 'linked kitchen % to user %', v_kitchen_id, v_user_id;
end $$;

commit;

-- ── 3. Prove it, without opening the app ──────────────────────────────────
-- Its own statement, after the commit: if anything here is wrong the link
-- still stands and he only loses the confirmation.

select
  k.id                        as kitchen_id,
  k.name                      as kitchen_name,
  u.id                        as user_id,
  m.role                      as member_role,
  m.created_at                as linked_at,
  u.role                      as users_role_after,
  u.role_selected             as role_selected_after,
  (select jsonb_agg(jsonb_build_object(
            'role', r.role, 'active', r.active, 'status', r.status)
          order by r.role)
     from public.user_roles r
    where r.user_id = u.id)   as user_roles_after
from public.kitchen_members m
join public.kitchens k on k.id = m.kitchen_id
join public.users u on u.id = m.user_id
where k.name = 'مطبخ الوعد'
  and public.normalize_phone(u.phone) = '201148414661';

-- ═══════════════════════════════════════════════════════════════════════════
-- After this: open `#/cook`.
--
--   * Panel shows «مطبخ الوعد» and his orders → done. The door and the panel
--     read two different sources; both are satisfied now.
--   * Panel shows the activation gate («مستنيين تفعيل المطبخ» and similar)
--     → the link landed but something else answers the panel; report it.
--   * He is still sent to the rider home → the guard's answer is not
--     `approved with a kitchen_id`, which means the read failed rather than
--     the data being absent; report that, do not run this file again.
--
-- This file changes no role, no account, and no code.
-- ═══════════════════════════════════════════════════════════════════════════
