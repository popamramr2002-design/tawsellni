-- ═══════════════════════════════════════════════════════════════════════════
-- 20270123_my_kitchen_status.sql — one answer to «where does she stand?»
-- ═══════════════════════════════════════════════════════════════════════════
-- The storefront showed «افتحي مطبخك» to every visitor, including the women who
-- already had a kitchen or an application under review, because nothing read
-- her state. The entry now reads this function once, before it draws anything,
-- and shows what it says.
--
-- It always returns exactly one row: 'none' for a stranger, for a signed-out
-- caller, and for anyone with neither a kitchen nor an application. An empty
-- result would be indistinguishable from a failed read at the client, and the
-- client deliberately refuses to turn a failed read into «none» — that would
-- put the start button back in front of a woman who has a kitchen.
--
-- Resolution, in order:
--   1. kitchen_members for auth.uid()       → approved, with her kitchen
--   2. kitchens.phone = her phone           → approved. Approval creates the
--      kitchen before the operator links her account (link_kitchen_member),
--      and in that window the button must not send her back to the form.
--   3. newest kitchen_applications by phone → pending or rejected, with the
--      date she applied and the operator's note
--   4. otherwise                            → none
-- Phones are compared on their last nine digits: the form accepts 01148414661,
-- the account may hold 201148414661, and both end in the same nine.
-- ═══════════════════════════════════════════════════════════════════════════

create or replace function public.my_kitchen_status()
returns table (
  state text,
  submitted_at timestamptz,
  note text,
  kitchen_id uuid,
  kitchen_name text
)
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_key text;
  v_kitchen record;
  v_app record;
begin
  if v_uid is null then
    return query select 'none'::text, null::timestamptz, null::text, null::uuid, null::text;
    return;
  end if;

  -- One key for every comparison: the last nine digits of her phone.
  select right(regexp_replace(coalesce(phone, ''), '[^0-9]', '', 'g'), 9)
    into v_key
    from public.users
   where id = v_uid;

  -- 1. linked to a kitchen: her own kitchen wins over any application row.
  select k.id, k.name into v_kitchen
    from public.kitchen_members m
    join public.kitchens k on k.id = m.kitchen_id
   where m.user_id = v_uid
   order by m.created_at
   limit 1;

  -- 2. approved, not linked yet: the kitchen carries her phone.
  if v_kitchen.id is null and length(coalesce(v_key, '')) = 9 then
    select k.id, k.name into v_kitchen
      from public.kitchens k
     where right(regexp_replace(coalesce(k.phone, ''), '[^0-9]', '', 'g'), 9) = v_key
     order by k.created_at desc
     limit 1;
  end if;

  if v_kitchen.id is not null then
    return query select 'approved'::text, null::timestamptz, null::text,
                        v_kitchen.id, v_kitchen.name;
    return;
  end if;

  -- 3. her newest application.
  if length(coalesce(v_key, '')) = 9 then
    select a.status, a.created_at, a.admin_note into v_app
      from public.kitchen_applications a
     where right(regexp_replace(coalesce(a.phone, ''), '[^0-9]', '', 'g'), 9) = v_key
     order by a.created_at desc
     limit 1;
  end if;

  if v_app.status is null then
    return query select 'none'::text, null::timestamptz, null::text, null::uuid, null::text;
  elsif v_app.status = 'approved' then
    -- An approved application whose kitchen could not be matched is still not
    -- «none»: she must never see the start form again.
    return query select 'approved'::text, v_app.created_at, null::text, null::uuid, null::text;
  elsif v_app.status = 'rejected' then
    return query select 'rejected'::text, v_app.created_at, v_app.admin_note,
                        null::uuid, null::text;
  else
    return query select 'pending'::text, v_app.created_at, null::text, null::uuid, null::text;
  end if;
end $$;

-- A signed-out visitor may ask: the storefront shows the entry before sign-in,
-- and 'none' is the honest answer for a caller with no identity. It reads only
-- the caller's own rows, so `authenticated` gains nothing beyond that.
revoke all on function public.my_kitchen_status() from public;
grant execute on function public.my_kitchen_status() to anon, authenticated;
