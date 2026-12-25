-- ── A kitchen is a home kitchen or a restaurant ────────────────────────────
-- His words: the role is «مطبخ» and not «طباخة», because it can be a man or a
-- restaurant. A kitchen record could not tell the two apart, and the distinction
-- is load-bearing: a restaurant owes papers a home kitchen does not, and the
-- operator sets those papers per role from the panel.
--
-- One fact, on the two tables that describe a kitchen: the application a person
-- submits, and the kitchen the platform runs. Both default to the home kitchen,
-- so nothing that exists today changes shape or meaning — a row written by an
-- old client, or by `submit_kitchen_application`, is a home kitchen until the
-- operator says otherwise.

alter table public.kitchen_applications
  add column if not exists kitchen_type text not null default 'home';

alter table public.kitchen_applications
  drop constraint if exists kitchen_applications_type_check;

alter table public.kitchen_applications
  add constraint kitchen_applications_type_check
  check (kitchen_type in ('home', 'restaurant'));

alter table public.kitchens
  add column if not exists kitchen_type text not null default 'home';

alter table public.kitchens
  drop constraint if exists kitchens_type_check;

alter table public.kitchens
  add constraint kitchens_type_check
  check (kitchen_type in ('home', 'restaurant'));

create index if not exists kitchens_type_idx
  on public.kitchens (kitchen_type);

comment on column public.kitchens.kitchen_type is
  'home = someone cooking at home; restaurant = a licensed kitchen with premises. Defaults to home. What a kitchen owes in papers differs by type, and the operator sets the type from the panel.';

comment on column public.kitchen_applications.kitchen_type is
  'The type the applicant declared, carried onto the kitchen when the application is approved. Defaults to home.';
