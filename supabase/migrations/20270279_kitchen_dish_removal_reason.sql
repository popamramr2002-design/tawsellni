-- ═══════════════════════════════════════════════════════════════════════════
-- 20270252_kitchen_dish_removal_reason.sql — a dish does not just disappear
-- ═══════════════════════════════════════════════════════════════════════════
-- The operator can remove a dish from a kitchen. Until now that was a bare
-- `delete` from the panel: the row was gone, and the cook was left with a gap in
-- her menu and no idea what she had done wrong. A deletion without a reason is
-- indistinguishable from a bug, from her side.
--
-- So the removal becomes a record and a message:
--   1. `kitchen_dish_removals` keeps the dish's name and the reason after the
--      row itself is gone — the delete destroys the only other copy;
--   2. `admin_remove_dish` is the only path: admin-only, refuses an empty reason,
--      writes the record, deletes the dish, and notifies the kitchen's owner;
--   3. `my_kitchen_dish_removals()` is how her app reads it back, so the sentence
--      she sees names the dish and repeats the operator's own words.
--
-- The notification is the app's existing channel (`notifications`), so it lands
-- wherever she already reads them; the read function exists because a
-- notification can be marked read and scrolled away, and the reason should still
-- be there when she opens her menu next week.
--
-- Verification: parsed with libpg_query and terminated. No database is touched.
-- ═══════════════════════════════════════════════════════════════════════════

create table if not exists public.kitchen_dish_removals (
  id uuid primary key default gen_random_uuid(),
  kitchen_id uuid not null references public.kitchens(id) on delete cascade,
  dish_id uuid not null,
  dish_name text not null,
  reason text not null check (length(btrim(reason)) >= 3),
  removed_by uuid references public.users(id) on delete set null,
  created_at timestamptz not null default now()
);

create index if not exists kitchen_dish_removals_kitchen_idx
  on public.kitchen_dish_removals (kitchen_id, created_at desc);

alter table public.kitchen_dish_removals enable row level security;

drop policy if exists "a cook reads her own removals" on public.kitchen_dish_removals;
create policy "a cook reads her own removals" on public.kitchen_dish_removals
  for select using (public.is_kitchen_member(kitchen_id) or public.is_admin());

-- ── The one way a dish is removed ──────────────────────────────────────────
create or replace function public.admin_remove_dish(
  p_dish_id uuid,
  p_reason text
) returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_dish public.kitchen_dishes%rowtype;
  v_owner uuid;
  v_reason text := btrim(coalesce(p_reason, ''));
begin
  if not public.is_admin() then
    return jsonb_build_object('error', 'unauthorized');
  end if;

  -- The reason is the point, not an optional note. Without it this is the silent
  -- deletion it replaces.
  if length(v_reason) < 3 then
    return jsonb_build_object('error', 'missing_reason',
      'hint', 'اكتب سبب الحذف — الطباخة لازم تعرف.');
  end if;

  select * into v_dish from public.kitchen_dishes where id = p_dish_id;
  if not found then
    return jsonb_build_object('error', 'dish_not_found');
  end if;

  insert into public.kitchen_dish_removals
    (kitchen_id, dish_id, dish_name, reason, removed_by)
  values
    (v_dish.kitchen_id, v_dish.id, v_dish.name, v_reason, auth.uid());

  delete from public.kitchen_dishes where id = v_dish.id;

  -- Whoever runs the kitchen hears about it, in her language, naming the dish.
  select m.user_id into v_owner
    from public.kitchen_members m
   where m.kitchen_id = v_dish.kitchen_id
   order by m.created_at
   limit 1;

  if v_owner is not null then
    insert into public.notifications (user_id, title, body, payload)
    values (
      v_owner,
      'اتشالت أكلة من مطبخك',
      'أكلة «' || v_dish.name || '» اتشالت من المنيو. السبب: ' || v_reason,
      jsonb_build_object(
        'type', 'kitchen_dish_removed',
        'kitchen_id', v_dish.kitchen_id,
        'dish_id', v_dish.id,
        'dish_name', v_dish.name,
        'reason', v_reason
      )
    );
  end if;

  return jsonb_build_object(
    'ok', true,
    'dish_name', v_dish.name,
    'reason', v_reason,
    'notified', v_owner is not null
  );
end $$;

revoke all on function public.admin_remove_dish(uuid, text) from public, anon;
grant execute on function public.admin_remove_dish(uuid, text) to authenticated;

-- ── What her app reads back ────────────────────────────────────────────────
create or replace function public.my_kitchen_dish_removals()
returns table (dish_name text, reason text, removed_at timestamptz)
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select r.dish_name, r.reason, r.created_at
    from public.kitchen_dish_removals r
    join public.kitchen_members m on m.kitchen_id = r.kitchen_id
   where m.user_id = auth.uid()
   order by r.created_at desc
   limit 20;
$$;

revoke all on function public.my_kitchen_dish_removals() from public, anon;
grant execute on function public.my_kitchen_dish_removals() to authenticated;
