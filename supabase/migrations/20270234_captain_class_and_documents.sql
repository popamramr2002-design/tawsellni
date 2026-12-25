-- ═══════════════════════════════════════════════════════════════════════════
-- 20270234_captain_class_and_documents.sql — a captain's class, and a check
-- that knows it
-- ═══════════════════════════════════════════════════════════════════════════
-- `role_required_documents` is a matrix over (role, vehicle_class, doc_kind,
-- side): a truck captain owes papers a scooter captain does not. Nothing on a
-- captain's record said which class he drives. `documents.vehicle_class` exists,
-- but only once a paper has been uploaded, so a captain who has uploaded nothing
-- has no class anywhere — and `role_docs_complete` did not read the class at all,
-- so every captain was measured against every class's papers.
--
-- This file gives the captain a class, sets it when a vehicle is activated,
-- makes the check read it, and gives the panel a way to see and fix the ones
-- with none. A null class is measured against the **light set** — `private`,
-- `scooter`, `tricycle`, `van` — because a captain who has not said what he
-- drives should owe what the smallest vehicle owes, not nothing and not a
-- truck's commercial papers.
--
-- Verification: parsed with libpg_query and terminated. No database is touched.
-- ═══════════════════════════════════════════════════════════════════════════

-- ── 1. The class on the captain ────────────────────────────────────────────
alter table public.captain_profiles
  add column if not exists vehicle_class text;

do $$
begin
  if not exists (
    select 1 from pg_constraint where conname = 'captain_profiles_vehicle_class_check'
  ) then
    alter table public.captain_profiles
      add constraint captain_profiles_vehicle_class_check
      check (vehicle_class is null or vehicle_class in (
        'private', 'scooter', 'tricycle', 'van',
        'truck', 'half_ton', 'quarter_ton', 'dyna', 'trailer', 'bus'
      ));
  end if;
end $$;

comment on column public.captain_profiles.vehicle_class is
  'What he drives, in the same vocabulary as role_required_documents.vehicle_class (20270234). Null means the panel has not recorded it yet; the document check reads a null class as the light set, and the panel lists these captains so the null gets fixed.';

-- ── 2. Backfill from the papers already uploaded ───────────────────────────
-- Only where the documents agree: one distinct class, no ambiguity. Anything
-- else stays null rather than being guessed.
update public.captain_profiles c
   set vehicle_class = d.cls
  from (
    select user_id, min(vehicle_class) as cls
      from public.documents
     where vehicle_class is not null
     group by user_id
    having count(distinct vehicle_class) = 1
  ) d
 where d.user_id = c.user_id
   and c.vehicle_class is null;

-- ── 3. A vehicle being activated sets the class ────────────────────────────
-- Same body as before, plus the class: a captain who has just had a vehicle
-- verified and made it active has told us what he drives, so the record keeps it.
create or replace function public.set_active_vehicle(p_vehicle uuid)
returns void
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_owner uuid;
  v_class text;
begin
  if auth.uid() is null then
    raise exception 'unauthorized' using errcode = '42501';
  end if;

  select captain_id, type into v_owner, v_class
    from public.vehicles where id = p_vehicle;

  if not found or v_owner <> auth.uid() then
    raise exception 'not_owner' using errcode = '42501';
  end if;

  if not exists (
    select 1 from public.vehicles where id = p_vehicle and verified
  ) then
    raise exception 'VEHICLE_NOT_APPROVED';
  end if;

  update public.vehicles
     set is_active = false
   where captain_id = auth.uid()
     and id <> p_vehicle;

  update public.vehicles
     set is_active = true
   where id = p_vehicle;

  -- 20270234: the class follows the vehicle he actually runs.
  if v_class in ('private', 'scooter', 'tricycle', 'van',
                 'truck', 'half_ton', 'quarter_ton', 'dyna', 'trailer', 'bus') then
    update public.captain_profiles
       set vehicle_class = v_class
     where user_id = auth.uid();
  end if;
end;
$function$;

-- ── 4. The check reads the class and the date ──────────────────────────────
-- Same signature, so every caller keeps working. A row applies when it is for
-- his role, for his class or for no class, and its `enforced_from` has arrived.
create or replace function public.role_docs_complete(p_user uuid, p_role public.user_role)
returns boolean
language sql
stable
security definer
set search_path to 'public'
as $function$
  with me as (
    select (select c.vehicle_class from public.captain_profiles c where c.user_id = p_user) as cls
  ),
  mine as (
    select unnest(
      case
        when p_role <> 'captain'::public.user_role then array[]::text[]
        -- Not recorded: the light set, which is what a captain who has not said
        -- what he drives owes. Recorded: his own class and nothing else.
        when (select cls from me) is null then array['private', 'scooter', 'tricycle', 'van']
        else array[(select cls from me)]
      end
    ) as vehicle_class
  )
  select not exists (
    select 1
      from public.role_required_documents r
     where r.role = p_role
       and r.required
       and (r.enforced_from is null or r.enforced_from <= current_date)
       and (
         r.vehicle_class is null
         or r.vehicle_class in (select m.vehicle_class from mine m)
       )
       and not exists (
         select 1
           from public.documents d
          where d.user_id = p_user
            and d.status = 'approved'
            and d.type = r.doc_kind
            and d.side = r.side
            and (
              d.role = p_role
              or r.doc_kind::text in ('selfie', 'national_id')
            )
       )
  );
$function$;

revoke all on function public.role_docs_complete(uuid, public.user_role) from public, anon;
grant execute on function public.role_docs_complete(uuid, public.user_role) to authenticated;

-- ── 5. The panel: who has no class, and a way to set it ────────────────────
create or replace function public.admin_captains_without_class()
returns table (user_id uuid, full_name text, phone text, is_online boolean, has_vehicle boolean, classes_on_documents text)
language sql
stable
security definer
set search_path to 'public'
as $function$
  select c.user_id,
         coalesce(u.full_name, ''),
         coalesce(u.phone, ''),
         coalesce(c.is_online, false),
         exists (select 1 from public.vehicles v where v.captain_id = c.user_id),
         coalesce((select string_agg(distinct d.vehicle_class, ',')
                     from public.documents d
                    where d.user_id = c.user_id and d.vehicle_class is not null), '')
    from public.captain_profiles c
    left join public.users u on u.id = c.user_id
   where c.vehicle_class is null
     and public.is_admin()
   order by coalesce(u.full_name, '');
$function$;

revoke all on function public.admin_captains_without_class() from public, anon;
grant execute on function public.admin_captains_without_class() to authenticated;

create or replace function public.admin_set_captain_class(p_user uuid, p_class text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  if not public.is_admin() then
    raise exception 'غير مصرح: تصنيف المركبة للأدمن فقط.' using errcode = '42501';
  end if;

  if p_class is not null and p_class not in ('private', 'scooter', 'tricycle', 'van',
                                             'truck', 'half_ton', 'quarter_ton', 'dyna', 'trailer', 'bus') then
    return jsonb_build_object('ok', false, 'error', 'unknown_class', 'class', p_class);
  end if;

  if not exists (select 1 from public.captain_profiles c where c.user_id = p_user) then
    return jsonb_build_object('ok', false, 'error', 'not_a_captain');
  end if;

  update public.captain_profiles set vehicle_class = p_class where user_id = p_user;

  return jsonb_build_object('ok', true, 'user_id', p_user, 'vehicle_class', p_class,
                            'docs_complete', public.role_docs_complete(p_user, 'captain'::public.user_role));
end;
$function$;

revoke all on function public.admin_set_captain_class(uuid, text) from public, anon;
grant execute on function public.admin_set_captain_class(uuid, text) to authenticated;

comment on function public.admin_set_captain_class(uuid, text) is
  'Sets a captain''s vehicle class from the panel and answers with the document check after the change (20270234). Null clears it back to "not recorded".';
