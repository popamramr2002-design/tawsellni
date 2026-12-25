-- ═══════════════════════════════════════════════════════════════════════════
-- 20270188_class_rows_copy_role_set.sql — a class can never end up asking for
-- less than the role
-- ═══════════════════════════════════════════════════════════════════════════
-- I made this mistake myself an hour ago: seeding three extra papers onto
-- «نقل» made the truck ask for those three **instead of** the eight every
-- captain must upload, because a class with its own rows replaces the role's
-- set. `add_class_document` guarded the panel's button; a direct insert — mine
-- included — walked straight past the guard.
--
-- So the rule moves into the table: the first row written for a class copies
-- the role-wide set into that class first. After that the class has its own
-- rows and adding to it is ordinary. Deleting the last class row is still the
-- one way back to inheriting, and it stays a deliberate act.
begin;

create or replace function public.role_required_documents_seed_class()
returns trigger
language plpgsql
security definer
set search_path = public
as $function$
begin
  if new.vehicle_class is null then
    return new;
  end if;

  -- Only the first row of a class seeds it. The trigger fires again for the
  -- rows it copies, and by then the class is no longer empty, so it stops.
  if exists (
    select 1 from public.role_required_documents
     where role = new.role
       and vehicle_class = new.vehicle_class
       and id <> new.id
  ) then
    return new;
  end if;

  insert into public.role_required_documents
    (role, vehicle_class, doc_kind, side, required, enforced_from, sort_order)
  select r.role, new.vehicle_class, r.doc_kind, r.side, r.required, r.enforced_from, r.sort_order
    from public.role_required_documents r
   where r.role = new.role
     and r.vehicle_class is null
     and not exists (
       select 1 from public.role_required_documents d
        where d.role = new.role
          and d.vehicle_class = new.vehicle_class
          and d.doc_kind = r.doc_kind
          and d.side = r.side
     )
   order by r.sort_order;

  return new;
end;
$function$;

drop trigger if exists role_required_documents_seed_class on public.role_required_documents;
create trigger role_required_documents_seed_class
  after insert on public.role_required_documents
  for each row execute function public.role_required_documents_seed_class();

-- Repair the six heavy classes I seeded before the trigger existed: they hold
-- the three optional papers and none of the eight every captain must upload.
insert into public.role_required_documents
  (role, vehicle_class, doc_kind, side, required, enforced_from, sort_order)
select r.role, c.key, r.doc_kind, r.side, r.required, r.enforced_from, r.sort_order
  from (values ('truck'), ('half_ton'), ('quarter_ton'), ('dyna'), ('trailer'), ('bus')) as c(key)
  cross join public.role_required_documents r
 where r.role = 'captain'::public.user_role
   and r.vehicle_class is null
   and not exists (
     select 1 from public.role_required_documents d
      where d.role = r.role
        and d.vehicle_class = c.key
        and d.doc_kind = r.doc_kind
        and d.side = r.side
   );

commit;
