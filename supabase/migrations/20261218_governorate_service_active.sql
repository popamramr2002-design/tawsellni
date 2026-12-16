-- Add a finer-grained flag so a governorate can be "admin-enabled" without
-- the passenger service being live there yet, and record the captain's
-- operating governorate.
alter table public.governorates
  add column if not exists service_active boolean not null default false;

update public.governorates
   set service_active = active
 where service_active is distinct from active;

alter table public.captain_profiles
  add column if not exists operating_governorate_id uuid
    references public.governorates (id) on delete set null;
