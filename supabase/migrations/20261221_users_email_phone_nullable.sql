-- Email accounts (created with Supabase Auth email + password) have no phone yet.
-- Allow a NULL phone for them and keep phone unique only when it is present.
alter table public.users alter column phone drop not null;

alter table public.users drop constraint if exists users_phone_key;

create unique index if not exists users_phone_unique
  on public.users (phone)
  where phone is not null and phone <> '';
