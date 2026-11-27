-- Admin-managed application settings.
-- Currently holds the brand palette under key = 'theme'; the mobile app reads it
-- at startup (lib/core/theme/theme_settings.dart) and falls back to the defaults.

create table if not exists public.app_settings (
  key text primary key,
  value jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now(),
  updated_by uuid references public.users (id) on delete set null
);

alter table public.app_settings enable row level security;

-- Everyone (including signed-out devices) may read the palette.
drop policy if exists "app settings are readable" on public.app_settings;
create policy "app settings are readable" on public.app_settings
  for select using (true);

-- Only admins may write.
drop policy if exists "admins write app settings" on public.app_settings;
create policy "admins write app settings" on public.app_settings
  for all using (is_admin()) with check (is_admin());

insert into public.app_settings (key, value)
values (
  'theme',
  jsonb_build_object(
    'primary', '#12A5DC',
    'accent', '#20C08B',
    'warning', '#F5A524',
    'danger', '#E5484D',
    'background', '#F5F8FB',
    'surface', '#FFFFFF',
    'text_primary', '#0F2131',
    'text_secondary', '#64798B'
  )
)
on conflict (key) do nothing;
