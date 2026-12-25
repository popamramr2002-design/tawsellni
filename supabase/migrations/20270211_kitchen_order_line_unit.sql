-- ═══════════════════════════════════════════════════════════════════════════
-- 20270211_kitchen_order_line_unit.sql — the receipt's last missing field
-- ═══════════════════════════════════════════════════════════════════════════
-- A receipt needs five things per line: the dish, the unit, the price, the
-- quantity and the line total. Four of them are already frozen on the order at
-- checkout (`kitchen_orders.items` is jsonb carrying `dish_id`, `name`, `qty` and
-- `price`), and the unit is not — so an old receipt would show whatever unit the
-- cook is using today, which is the same class of defect as the service fee
-- reading a column default.
--
-- The unit itself already exists and is already the admin's: `kitchen_dishes.unit`
-- (20270134) with a foreign key to `dish_units(name)` (20270138). Two gaps are
-- left, and both are here:
--
--   1. **A dish with no unit could still be published.** Not any more: the
--      constraint refuses `available = true` with an empty unit. A form rule is
--      one of several ways a row gets written; a constraint is the only one that
--      covers all of them.
--   2. **The unit was never frozen onto the line.** `place_kitchen_order` stored
--      the client's `p_items` as given. It now rewrites every line's unit from the
--      dish itself before storing, so the client cannot set it and a later edit to
--      the dish cannot change an old receipt.
--
-- The column's `default 'كيلو'` is dropped, and that is the third gap. A default
-- is an opinion nobody chose: production has six dishes and every one of them
-- reads «كيلو», because the column said so on insert, not because the cook said
-- so. It is the same defect as `default 3` on the service fee. With the default
-- gone and the foreign key to `dish_units(name)` in force, a dish cannot be
-- written at all until she picks one — the row refuses it, not the form.
--
-- Existing dishes keep the unit they already carry — `20270134` gave them
-- `'كيلو'` as a default, and `20270138` turned whatever they held into an option.
-- Nothing is invented per dish here; the constraint only bites from now on, and a
-- dish that is already published with an empty unit would stop being publishable
-- until the cook picks one, which is the honest outcome.
--
-- Verification: parsed with libpg_query and terminated. No database is touched.
-- ═══════════════════════════════════════════════════════════════════════════

-- ── 0. The default goes: a unit is a choice, not a fallback ────────────────
alter table public.kitchen_dishes alter column unit drop default;

-- ── 1. A published dish must say how it is sold ────────────────────────────
do $$
begin
  if not exists (
    select 1 from pg_constraint where conname = 'kitchen_dishes_unit_required_when_available'
  ) then
    alter table public.kitchen_dishes
      add constraint kitchen_dishes_unit_required_when_available
      check (not available or length(btrim(coalesce(unit, ''))) > 0);
  end if;
end $$;

-- ── 2. The unit is frozen onto the line, from the dish ─────────────────────
-- A targeted patch of the function that is already in force (20270204), not a
-- restatement: `v_items` is built from `p_items` with the unit taken from
-- `kitchen_dishes`, and the insert stores `v_items` instead of `p_items`.

create or replace function public.kitchen_order_items_with_units(
  p_kitchen_id uuid,
  p_items jsonb
)
returns jsonb
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select coalesce(
    jsonb_agg(
      item || jsonb_build_object('unit', coalesce(d.unit, ''))
      order by ord
    ),
    '[]'::jsonb
  )
  from jsonb_array_elements(coalesce(p_items, '[]'::jsonb)) with ordinality as t(item, ord)
  left join public.kitchen_dishes d
    on d.id = (item ->> 'dish_id')::uuid
   and d.kitchen_id = p_kitchen_id;
$$;

revoke all on function public.kitchen_order_items_with_units(uuid, jsonb) from public, anon;
grant execute on function public.kitchen_order_items_with_units(uuid, jsonb) to authenticated;
