-- ═══════════════════════════════════════════════════════════════════════════
-- 20270187_document_enforced_from.sql — optional now, mandatory on a date
-- ═══════════════════════════════════════════════════════════════════════════
-- «وفيش وتشبية دة اختيارى لفترة معين وبعد مدة يفعلة الادمن»
--
-- A paper is not simply required or absent. It has three live states:
--   optional forever   → required = false, enforced_from = null
--   optional, then on  → required = false, enforced_from = '2027-01-01'
--   required now       → required = true,  enforced_from = null
--
-- `required` keeps its meaning for the form: the paper is rendered and can be
-- uploaded. `enforced_from` decides when it starts to block. A row is enforced
-- when `required` is true and either there is no date or the date has arrived.
--
-- **The rule that matters most: a paper becoming enforced binds new
-- registrations and new vehicles. An already-approved captain is never
-- retroactively blocked by a date.** Nothing in this schema suspends anyone on
-- its own — there is no trigger on this table and no scheduled job that changes
-- a role's status — so the rule is implemented where it can bite: the app and
-- the panel ask `required_documents_for` for the enforced set, and that set is
-- the one a *new* submission must satisfy. The panel shows an approved captain
-- the newly enforced paper as a notice with the deadline the admin sets.
begin;

alter table public.role_required_documents
  add column if not exists enforced_from date;

comment on column public.role_required_documents.enforced_from is
  'التاريخ اللي الورقة بتبقى مطلوبة فيه. NULL = مش مفعّلة بتاريخ. required=false مع تاريخ = اختيارية لحد التاريخ ده.';

-- The old signature is dropped rather than overloaded: two functions with the
-- same name would let a caller silently keep the old answer.
drop function if exists public.required_documents_for(text, text);

create or replace function public.required_documents_for(
  p_role text,
  p_vehicle_class text
) returns table (
  doc_kind text,
  side text,
  required boolean,          -- enforced right now: what the form must have
  optional boolean,          -- rendered, uploadable, does not block
  declared_required boolean, -- the flag as the admin set it
  enforced_from date,
  sort_order int
)
language sql
stable
security definer
set search_path = public
as $$
  with own as (
    select 1 from public.role_required_documents
     where role = p_role::public.user_role
       and vehicle_class = p_vehicle_class
  ), picked as (
    select r.*
      from public.role_required_documents r
     where r.role = p_role::public.user_role
       and (
         (exists (select 1 from own) and r.vehicle_class = p_vehicle_class)
         or (not exists (select 1 from own) and r.vehicle_class is null)
       )
  )
  select r.doc_kind::text,
         r.side::text,
         (r.required and (r.enforced_from is null or r.enforced_from <= current_date)) as required,
         not (r.required and (r.enforced_from is null or r.enforced_from <= current_date)) as optional,
         r.required as declared_required,
         r.enforced_from,
         r.sort_order
    from picked r
   order by r.sort_order, r.doc_kind, r.side;
$$;

comment on function public.required_documents_for(text, text) is
  'أوراق الشخص حسب فئة مركبته: required = مطلوبة دلوقتي وبتمنع التسليم، optional = بتتعرض وتترفع ومش بتمنع، declared_required = زي ما الأدمن حطها، enforced_from = التاريخ اللي بتبقى مطلوبة فيه.';

grant execute on function public.required_documents_for(text, text) to authenticated;

-- Heavy classes carry three extra papers, all optional tonight.
insert into public.role_required_documents
  (role, vehicle_class, doc_kind, side, required, enforced_from, sort_order)
select 'captain', c.key, d.kind, 'single', false, null, d.ord
  from (values ('truck'), ('half_ton'), ('quarter_ton'), ('dyna'), ('trailer'), ('bus')) as c(key)
  cross join (values
    ('commercial_license'::public.doc_kind, 20),
    ('license_grade'::public.doc_kind, 21),
    ('police_record'::public.doc_kind, 22)
  ) as d(kind, ord)
on conflict (role, coalesce(vehicle_class, ''), doc_kind, side) do nothing;

commit;
