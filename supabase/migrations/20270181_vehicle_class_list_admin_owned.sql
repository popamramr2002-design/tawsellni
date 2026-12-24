-- ═══════════════════════════════════════════════════════════════════════════
-- 20270181_vehicle_class_list_admin_owned.sql — the classes are his list
-- ═══════════════════════════════════════════════════════════════════════════
-- «انا مش عايز مركبات مالهاش لازمة يعنى اى مركبة يتم اخذها من الادمن» — the
-- class list is admin-owned, and a class nobody rides is a box the customer has
-- to read for nothing.
--
-- The table is already the source: `vehicle_types(key, name_ar, active,
-- sort_order)`. What was missing was the discipline around it, so this adds the
-- rules and applies the list he gave:
--
--   1. A class with a registered vehicle is **disabled, never deleted.** The
--      delete is refused by the database, because a delete would orphan a
--      captain's vehicle and a vehicle with no class is a registration nobody
--      can review.
--   2. `name_ar` must be Arabic. A Latin name is how `car` got in beside
--      «ملاكي» and reached a customer in an Arabic app.
--   3. The order is his, and it is a column, not a comment.
-- ═══════════════════════════════════════════════════════════════════════════

-- ── 0. The Latin duplicate becomes Arabic before the rule can be added ─────
-- `car` is the legacy duplicate of «ملاكي» and one vehicle is registered on it,
-- so it is renamed and disabled rather than deleted: that vehicle keeps a class
-- it can be reviewed under, and the picker stops offering it.
update public.vehicle_types
   set name_ar = 'ملاكي (فئة قديمة)', active = false, updated_at = now()
 where key = 'car';

-- ── 1. Arabic only, enforced where it is written ───────────────────────────
alter table public.vehicle_types drop constraint if exists vehicle_types_name_ar_arabic;
alter table public.vehicle_types
  add constraint vehicle_types_name_ar_arabic
  check (name_ar !~ '[A-Za-z]' and name_ar ~ '[ء-ي]');

comment on constraint vehicle_types_name_ar_arabic on public.vehicle_types is
  'The name the customer reads is Arabic. `car` beside «ملاكي» is the reason this exists.';

-- ── 2. A class with a vehicle cannot be deleted, only disabled ─────────────
create or replace function public.vehicle_type_refuse_delete()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  used int;
begin
  select count(*) into used from public.vehicles where type = old.key;
  if used > 0 then
    raise exception 'فيه % مركبة مسجّلة على الفئة «%». وقّفها بدل ما تمسحها.', used, old.name_ar
      using errcode = 'foreign_key_violation';
  end if;
  return old;
end;
$$;

drop trigger if exists vehicle_type_refuse_delete on public.vehicle_types;
create trigger vehicle_type_refuse_delete
  before delete on public.vehicle_types
  for each row execute function public.vehicle_type_refuse_delete();

-- ── 3. His list, in his order ──────────────────────────────────────────────
-- No vehicle is registered on these three, so they go.
delete from public.vehicle_types
 where key in ('fine', 'bicycle', 'tuk_tuk')
   and not exists (select 1 from public.vehicles v where v.type = vehicle_types.key);

update public.vehicle_types set sort_order = s.n, updated_at = now()
  from (values
    ('private', 10), ('van', 20), ('bus', 30), ('scooter', 40), ('tricycle', 50),
    ('quarter_ton', 60), ('half_ton', 70), ('dyna', 80), ('truck', 90), ('trailer', 100)
  ) as s(key, n)
 where public.vehicle_types.key = s.key;
