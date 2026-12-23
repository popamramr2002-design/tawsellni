-- Saved places used by the map picker's «المفضلة» shortcuts.
-- Mirrors lib/core/services/saved_places_service.dart so the shortcuts can be
-- synced for signed-in riders without changing the local-first behaviour.
create table if not exists public.saved_places (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  label text not null,
  lat double precision not null,
  lng double precision not null,
  address text not null default '',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (user_id, label)
);

alter table public.saved_places enable row level security;

drop policy if exists "saved_places owner read" on public.saved_places;
drop policy if exists "saved_places owner write" on public.saved_places;

create policy "saved_places owner read" on public.saved_places
  for select using (auth.uid() = user_id);

create policy "saved_places owner write" on public.saved_places
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

create index if not exists saved_places_user_idx on public.saved_places (user_id);

-- The platform's default privileges hand a new table in `public` full grants for
-- `anon` as well, and this table holds one rider's home and work addresses. A
-- guest has no auth.uid(), so every row would be invisible to RLS anyway — but a
-- grant nobody needs is a hole waiting for the day the policy changes. Anon gets
-- nothing; authenticated gets exactly the four verbs the service uses.
revoke all on public.saved_places from anon;
grant select, insert, update, delete on public.saved_places to authenticated;
