-- Multi-role support: a user can hold several roles (rider, captain, artisan,
-- guardian, delivery_agent) and activate each by uploading required documents.
--
-- Backward compatible: `users.role` stays the "active" role used by all existing
-- RLS / RPCs. `user_roles` is the source of truth for which roles a user has.

-- ---------- 1. extend the user_role enum ----------
do $$ begin
  alter type public.user_role add value if not exists 'artisan';
exception when duplicate_object then null; end $$;
do $$ begin
  alter type public.user_role add value if not exists 'guardian';
exception when duplicate_object then null; end $$;
do $$ begin
  alter type public.user_role add value if not exists 'delivery_agent';
exception when duplicate_object then null; end $$;

-- ---------- 2. user_roles junction (which roles a user holds) ----------
create table if not exists public.user_roles (
  user_id  uuid not null references public.users(id) on delete cascade,
  role     public.user_role not null,
  active   boolean not null default false,   -- currently selected role
  status   text not null default 'pending',  -- pending | approved | rejected | suspended
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (user_id, role)
);
create index if not exists user_roles_user_idx on public.user_roles (user_id, active);
create index if not exists user_roles_role_idx on public.user_roles (role, status);

-- ---------- 3. role activation requests (document upload per role) ----------
create table if not exists public.role_activation_requests (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid not null references public.users(id) on delete cascade,
  role         public.user_role not null,
  status       text not null default 'pending',  -- pending | approved | rejected | cancelled
  notes        text,
  reviewed_by  uuid references public.users(id) on delete set null,
  reviewed_at  timestamptz,
  reject_reason text,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);
create index if not exists role_activation_user_idx on public.role_activation_requests (user_id, role, created_at desc);
create index if not exists role_activation_status_idx on public.role_activation_requests (status, created_at desc);

-- ---------- 4. role required documents (config: which docs each role needs) ----------
create table if not exists public.role_required_documents (
  role     public.user_role not null,
  doc_kind public.doc_kind not null,
  side     public.doc_side not null default 'single',
  required boolean not null default true,
  sort_order int not null default 0,
  primary key (role, doc_kind, side)
);

-- seed required documents per role
insert into public.role_required_documents (role, doc_kind, side, required, sort_order) values
  ('captain',        'selfie',           'single', true, 1),
  ('captain',        'national_id',      'front',  true, 2),
  ('captain',        'national_id',      'back',   true, 3),
  ('captain',        'driving_license',  'front',  true, 4),
  ('captain',        'vehicle_license',  'front',  true, 5),
  ('captain',        'vehicle_photo',    'single', true, 6),
  ('artisan',        'selfie',           'single', true, 1),
  ('artisan',        'national_id',      'front',  true, 2),
  ('artisan',        'national_id',      'back',   true, 3),
  ('artisan',        'police_record',    'single', false, 4),
  ('delivery_agent', 'selfie',           'single', true, 1),
  ('delivery_agent', 'national_id',      'front',  true, 2),
  ('delivery_agent', 'national_id',      'back',   true, 3),
  ('delivery_agent', 'driving_license',  'front',  false, 4),
  ('guardian',       'selfie',           'single', true, 1),
  ('guardian',       'national_id',      'front',  true, 2),
  ('guardian',       'national_id',      'back',   true, 3)
on conflict (role, doc_kind, side) do nothing;

-- ---------- 5. profile tables for new roles ----------
create table if not exists public.artisan_profiles (
  user_id     uuid primary key references public.users(id) on delete cascade,
  specialty   text,                      -- plumbing | electrical | carpentry | etc.
  experience_years int not null default 0,
  active      boolean not null default false,
  docs_verified boolean not null default false,
  rating      numeric(3,2) not null default 5.0,
  ratings_count int not null default 0,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

create table if not exists public.delivery_agent_profiles (
  user_id     uuid primary key references public.users(id) on delete cascade,
  vehicle_type text,                     -- bike | car | scooter
  active      boolean not null default false,
  docs_verified boolean not null default false,
  rating      numeric(3,2) not null default 5.0,
  ratings_count int not null default 0,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

-- guardian needs no extra profile table; guardians are identified by having
-- at least one row in `students` (existing school transport schema).

-- ---------- 6. extend documents table to support all roles ----------
-- documents.captain_id → make it a generic user_id reference
do $$ begin
  alter table public.documents rename column captain_id to user_id;
exception when undefined_column then null; end $$;

-- add role column to documents to know which role the doc belongs to
alter table public.documents
  add column if not exists role public.user_role;

-- backfill role for existing documents
update public.documents set role = 'captain' where role is null;

-- make role not null with default
alter table public.documents
  alter column role set default 'captain';

-- update unique constraint to include role
alter table public.documents drop constraint if exists documents_captain_id_type_side_key;
alter table public.documents drop constraint if exists documents_user_id_type_side_key;
alter table public.documents
  add constraint documents_user_role_type_side_key
  unique (user_id, role, type, side);

-- ---------- 7. RPC: activate a role (idempotent) ----------
create or replace function public.activate_role(p_role public.user_role)
returns void language plpgsql security definer set search_path = public as $$
begin
  -- insert into user_roles if not exists
  insert into public.user_roles (user_id, role, active, status)
  values (auth.uid(), p_role, false, 'pending')
  on conflict (user_id, role) do nothing;

  -- create profile if needed
  if p_role = 'captain' then
    insert into public.captain_profiles (user_id) values (auth.uid())
    on conflict (user_id) do nothing;
  elsif p_role = 'artisan' then
    insert into public.artisan_profiles (user_id) values (auth.uid())
    on conflict (user_id) do nothing;
  elsif p_role = 'delivery_agent' then
    insert into public.delivery_agent_profiles (user_id) values (auth.uid())
    on conflict (user_id) do nothing;
  end if;

  -- create activation request if none pending
  if not exists (
    select 1 from public.role_activation_requests
    where user_id = auth.uid() and role = p_role and status = 'pending'
  ) then
    insert into public.role_activation_requests (user_id, role, status)
    values (auth.uid(), p_role, 'pending');
  end if;
end $$;

-- ---------- 8. RPC: switch active role ----------
create or replace function public.switch_active_role(p_role public.user_role)
returns void language plpgsql security definer set search_path = public as $$
begin
  -- verify user has this role approved
  if not exists (
    select 1 from public.user_roles
    where user_id = auth.uid() and role = p_role and status = 'approved'
  ) then
    raise exception 'role_not_approved';
  end if;

  -- deactivate all
  update public.user_roles set active = false where user_id = auth.uid();
  -- activate selected
  update public.user_roles set active = true where user_id = auth.uid() and role = p_role;
  -- update users.role (active role)
  update public.users set role = p_role, role_selected = true where id = auth.uid();
end $$;

-- ---------- 9. RLS policies ----------
alter table public.user_roles enable row level security;
alter table public.role_activation_requests enable row level security;
alter table public.role_required_documents enable row level security;
alter table public.artisan_profiles enable row level security;
alter table public.delivery_agent_profiles enable row level security;

-- user_roles: read own, admin reads all
drop policy if exists "read own user_roles" on public.user_roles;
create policy "read own user_roles" on public.user_roles for select
  to authenticated using (user_id = auth.uid() or is_admin());

drop policy if exists "insert own user_roles" on public.user_roles;
create policy "insert own user_roles" on public.user_roles for insert
  to authenticated with check (user_id = auth.uid());

-- role_activation_requests: read own, admin reads all
drop policy if exists "read own role_activation" on public.role_activation_requests;
create policy "read own role_activation" on public.role_activation_requests for select
  to authenticated using (user_id = auth.uid() or is_admin());

drop policy if exists "insert own role_activation" on public.role_activation_requests;
create policy "insert own role_activation" on public.role_activation_requests for insert
  to authenticated with check (user_id = auth.uid());

-- role_required_documents: read all authenticated
drop policy if exists "read role_required_documents" on public.role_required_documents;
create policy "read role_required_documents" on public.role_required_documents for select
  to authenticated using (true);

-- artisan_profiles: read own + admin
drop policy if exists "read own artisan_profile" on public.artisan_profiles;
create policy "read own artisan_profile" on public.artisan_profiles for select
  to authenticated using (user_id = auth.uid() or is_admin());

drop policy if exists "write own artisan_profile" on public.artisan_profiles;
create policy "write own artisan_profile" on public.artisan_profiles for all
  to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());

-- delivery_agent_profiles: read own + admin
drop policy if exists "read own delivery_agent_profile" on public.delivery_agent_profiles;
create policy "read own delivery_agent_profile" on public.delivery_agent_profiles for select
  to authenticated using (user_id = auth.uid() or is_admin());

drop policy if exists "write own delivery_agent_profile" on public.delivery_agent_profiles;
create policy "write own delivery_agent_profile" on public.delivery_agent_profiles for all
  to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());

-- documents: update RLS for new column (user_id instead of captain_id)
drop policy if exists "read own documents" on public.documents;
create policy "read own documents" on public.documents for select
  to authenticated using (user_id = auth.uid() or is_admin());

drop policy if exists "write own documents" on public.documents;
create policy "write own documents" on public.documents for all
  to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());

-- ---------- 10. updated_at triggers ----------
do $$
declare t text;
begin
  foreach t in array array['user_roles', 'role_activation_requests', 'artisan_profiles', 'delivery_agent_profiles'] loop
    execute format('drop trigger if exists %I_updated_at on %I', t, t);
    execute format('create trigger %I_updated_at before update on %I for each row execute function set_updated_at()', t, t);
  end loop;
end $$;

-- ---------- 11. helper: check if user has a role ----------
create or replace function public.has_role(p_role public.user_role)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.user_roles
    where user_id = auth.uid() and role = p_role and status = 'approved'
  );
$$;

-- ---------- 12. helper: get user's roles ----------
create or replace function public.my_roles()
returns setof public.user_role language sql stable security definer set search_path = public as $$
  select role from public.user_roles
  where user_id = auth.uid() and status = 'approved';
$$;