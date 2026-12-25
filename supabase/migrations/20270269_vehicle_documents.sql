-- ── A vehicle's papers belong to that vehicle ──────────────────────────────
-- His words: «كل مركبة هتتسجل يتم رفع المستندات الخاصة بها وتظهر نوع المركبة
-- وبياناتها فى حالة طلب تسجيل دور كابتن / مندوب» — a second vehicle brings its
-- own licence and its own photo, and each vehicle shows its type and details.
--
-- `documents` was keyed on (user_id, role, type, side), so a captain could hold
-- exactly one رخصة مركبة and one صورة مركبة for all his vehicles. This adds the
-- vehicle dimension to the row.
--
-- ── What happens to the papers already stored ──────────────────────────────
-- Nothing is deleted, moved or re-pointed. Every existing row keeps
-- `vehicle_id = null`, which is a meaning of its own: «the paper of the person,
-- for this role» — a driving licence, an ID, a selfie, and also the vehicle
-- licence and photo that were uploaded before this migration existed. Those
-- still count for the role exactly as they did (the completeness rule reads
-- role + type + side and does not look at the vehicle), so no captain loses
-- access to work on the day this runs.
--
-- The unique key is replaced, not widened in place, and the new indexes are
-- created *before* the old constraint is dropped, so there is no moment when two
-- rows of the same paper could slip in. Two partial indexes instead of one
-- three-column-plus-null key, because a unique index treats NULLs as distinct:
-- with a single key over (…, vehicle_id) a captain could accumulate several
-- «person» rows for the same paper, which is the hole the old key closed.
--
-- Backfill is deliberately not guessed: the app cannot know which of a
-- captain's vehicles an old licence belonged to, so it stays on the person and
-- the screens read a person-level vehicle paper as «المركبة الأولى» until he
-- re-uploads it against a vehicle.

alter table public.documents
  add column if not exists vehicle_id uuid;

do $$
begin
  alter table public.documents
    add constraint documents_vehicle_fk
    foreign key (vehicle_id) references public.vehicles(id) on delete cascade;
exception
  when duplicate_object then null;
end $$;

comment on column public.documents.vehicle_id is
  'The vehicle this paper belongs to. Null = the person''s paper for this role (a licence, an ID, a selfie) or a vehicle paper uploaded before per-vehicle documents existed.';

-- ── The new keys, before the old one goes ─────────────────────────────────
create unique index if not exists documents_person_paper_key
  on public.documents (user_id, role, type, side)
  where vehicle_id is null;

create unique index if not exists documents_vehicle_paper_key
  on public.documents (user_id, role, type, side, vehicle_id)
  where vehicle_id is not null;

-- ── The old key ───────────────────────────────────────────────────────────
-- Its name is the one `20261225` created. If a database still carries an older
-- name, the `drop … if exists` lines below cover it; a leftover wide key would
-- make a second vehicle's paper collide with the first's, which is the exact
-- thing this migration exists to allow, so the property is asserted at the end.
alter table public.documents drop constraint if exists documents_user_role_type_side_key;
alter table public.documents drop constraint if exists documents_user_id_type_side_key;
alter table public.documents drop constraint if exists documents_captain_id_type_side_key;

-- ── A vehicle may only be attached to its owner's paper ───────────────────
-- RLS checks `user_id = auth.uid()`; it says nothing about the vehicle in the
-- row, so without this a captain could file a licence against somebody else's
-- vehicle and the owner's screens would show it.
create or replace function public.documents_vehicle_belongs_to_owner()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if new.vehicle_id is not null then
    if not exists (
      select 1 from public.vehicles v
       where v.id = new.vehicle_id
         and v.captain_id = new.user_id
    ) then
      raise exception 'VEHICLE_NOT_OWNED';
    end if;
  end if;
  return new;
end $$;

drop trigger if exists documents_vehicle_owner_check on public.documents;
create trigger documents_vehicle_owner_check
  before insert or update of vehicle_id on public.documents
  for each row execute function public.documents_vehicle_belongs_to_owner();

revoke all on function public.documents_vehicle_belongs_to_owner() from public, anon;

-- ── The properties, asserted rather than assumed ──────────────────────────
do $$
declare
  v_wide_key int;
  v_person_index int;
  v_vehicle_index int;
begin
  -- No unique key may still cover (user_id, role, type, side) without the
  -- vehicle, or a second vehicle's paper is refused.
  select count(*) into v_wide_key
    from pg_constraint c
    join pg_class t on t.oid = c.conrelid
   where t.relname = 'documents'
     and c.contype = 'u'
     and (
       select array_agg(a.attname::text order by a.attname)
         from unnest(c.conkey) as k(attnum)
         join pg_attribute a on a.attrelid = t.oid and a.attnum = k.attnum
     ) = array['role', 'side', 'type', 'user_id']::text[];
  if v_wide_key > 0 then
    raise exception 'documents: a unique key without the vehicle is still present';
  end if;

  select count(*) into v_person_index from pg_indexes
   where schemaname = 'public' and indexname = 'documents_person_paper_key';
  select count(*) into v_vehicle_index from pg_indexes
   where schemaname = 'public' and indexname = 'documents_vehicle_paper_key';
  if v_person_index <> 1 or v_vehicle_index <> 1 then
    raise exception 'documents: the per-vehicle keys are missing';
  end if;
end $$;
