-- 20270337_one_owner_per_kitchen.sql — a kitchen has one owner, and the
-- database now says so.
--
-- A kitchen has one owner. The database never said so.
--
-- `kitchen_members` is keyed on (kitchen_id, user_id), so the two link
-- functions — `approve_kitchen_application` and `link_kitchen_owner` — could
-- insert `role = 'owner'` a second time and the `on conflict (kitchen_id,
-- user_id) do nothing` never fired, because the second row was a different
-- account, not the same one. That is how مطبخ الوعد ended up with two owners on
-- two of the same person's phone numbers: the guard was on the pair, and the
-- thing that needs guarding is the kitchen.
--
-- The rule matters beyond tidiness: the refusal case (20270336) charges the
-- kitchen's owner when the kitchen is at fault, and it refuses to rule when the
-- owner is not exactly one. Without this constraint that refusal would fire on
-- real data for ever.
--
-- APPLY ONLY AFTER THE DUPLICATE OWNER ROWS ARE RESOLVED — the unique index
-- cannot be created while a kitchen has two. The check at the bottom names the
-- kitchens that still do, so this file fails loudly instead of half-applying.

-- Refuse a second owner with a name, not with a raw unique violation.
create or replace function public.kitchen_owner_guard()
returns trigger
language plpgsql
as $$
begin
  if new.role = 'owner' and exists (
    select 1 from public.kitchen_members m
     where m.kitchen_id = new.kitchen_id
       and m.role = 'owner'
       and m.user_id <> new.user_id
  ) then
    raise exception 'kitchen_already_has_owner'
      using errcode = '23505',
            hint = 'A kitchen has one owner. Move the existing owner to helper first, or remove the row.';
  end if;
  return new;
end $$;

drop trigger if exists trg_kitchen_one_owner on public.kitchen_members;
create trigger trg_kitchen_one_owner
  before insert or update of role on public.kitchen_members
  for each row execute function public.kitchen_owner_guard();

-- And the index that makes it true even for a writer that bypasses the trigger.
create unique index if not exists kitchen_members_one_owner_idx
  on public.kitchen_members (kitchen_id)
  where role = 'owner';

do $$
declare
  v_bad text;
begin
  select string_agg(k.name || ' (' || k.id::text || ')', ', ')
    into v_bad
    from (
      select kitchen_id
        from public.kitchen_members
       where role = 'owner'
       group by kitchen_id
      having count(*) > 1
    ) dup
    join public.kitchens k on k.id = dup.kitchen_id;

  if v_bad is not null then
    raise exception 'kitchens with more than one owner: %', v_bad;
  end if;
end $$;
