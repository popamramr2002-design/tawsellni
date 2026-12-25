-- ═══════════════════════════════════════════════════════════════════════════
-- 20270175_kitchen_claim.sql — the third wall, and it was the only one that
-- mattered
-- ═══════════════════════════════════════════════════════════════════════════
-- The cook role had three walls, and the first two were visible:
--
--   1. There was no tile for it in the role picker, so nobody could choose it.
--   2. The landing rule sent a cook nowhere, because nobody could be one.
--
-- The third was invisible until the first two were fixed, and it is the one that
-- would have made the other two pointless: `my_kitchens()` returns rows from
-- `kitchen_members` only, and a kitchen created by an approval has no member row
-- until an operator runs `link_kitchen_member`. So a cook could sign up, be
-- approved, hold the role, and still open her panel onto the activation gate.
-- The door would open onto a wall.
--
-- This file gives her the one call that closes it, and only for her:
-- `claim_my_kitchen()` links the signed-in account to the kitchen whose phone is
-- her own phone, on the same last-nine-digits rule `my_kitchen_status()` already
-- uses to decide she is an owner. It cannot link her to anyone else's kitchen,
-- because the comparison is against the phone on her own `users` row.
--
-- What it writes, and nothing else:
--   * one `kitchen_members` row (role 'owner') when she has none at all;
--   * one `user_roles` cook row, approved and NOT active, when she has none.
--
-- What it never does: change `users.role`, set `user_roles.active = true`,
-- move a kitchen between accounts, or link an account that already belongs to a
-- kitchen. Running it twice is the same as running it once.
--
-- Verification: parsed with libpg_query (scripts/check_sql_parses.py) and
-- terminated. No database is touched by this repository.
-- ═══════════════════════════════════════════════════════════════════════════

create or replace function public.claim_my_kitchen()
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_uid      uuid := auth.uid();
  v_key      text;
  v_kitchen  uuid;
  v_kitchen_name text;
  v_linked   int;
begin
  if v_uid is null then
    return jsonb_build_object('linked', false, 'reason', 'not_signed_in');
  end if;

  -- She belongs to a kitchen already: this call is not hers to make.
  select count(*) into v_linked
    from public.kitchen_members m
   where m.user_id = v_uid;

  if v_linked > 0 then
    return jsonb_build_object('linked', false, 'reason', 'already_linked');
  end if;

  -- Her own phone, from her own row. Never a number passed in by the caller.
  select right(regexp_replace(coalesce(u.phone, ''), '[^0-9]', '', 'g'), 9)
    into v_key
    from public.users u
   where u.id = v_uid
     and u.deleted_at is null;

  if v_key is null or length(v_key) < 9 then
    return jsonb_build_object('linked', false, 'reason', 'no_phone');
  end if;

  select k.id, k.name
    into v_kitchen, v_kitchen_name
    from public.kitchens k
   where right(regexp_replace(coalesce(k.phone, ''), '[^0-9]', '', 'g'), 9) = v_key
   order by k.created_at
   limit 1;

  if v_kitchen is null then
    return jsonb_build_object('linked', false, 'reason', 'no_kitchen_for_phone');
  end if;

  insert into public.kitchen_members (kitchen_id, user_id, role)
  values (v_kitchen, v_uid, 'owner')
  on conflict (kitchen_id, user_id) do nothing;

  -- Approved but not active: which role is active stays her choice, and the
  -- account screen is where she makes it.
  insert into public.user_roles (user_id, role, active, status)
  values (v_uid, 'cook', false, 'approved')
  on conflict (user_id, role) do nothing;

  return jsonb_build_object(
    'linked', true,
    'kitchen_id', v_kitchen,
    'kitchen_name', v_kitchen_name
  );
end $$;

revoke all on function public.claim_my_kitchen() from public, anon;
grant execute on function public.claim_my_kitchen() to authenticated;
