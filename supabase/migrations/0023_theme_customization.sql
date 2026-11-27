-- Phase A — Step 3: theme customisation.
--
-- The brand palette already lives in app_settings under key = 'theme' (see
-- 0012_app_settings.sql). The new screens also need a font choice, a scale and
-- one colour per ride tier, so those become columns on the same table; the
-- dashboard (admin/app/settings/page.tsx) and the app both read the same row.
--
-- `use_new_shells` is the remote half of the Step 2 feature flag
-- (lib/core/config/feature_flags.dart -> FeatureFlags.useNewShellsKey).
-- It starts as false so every existing device keeps the six-tab navigation.

alter table public.app_settings
  add column if not exists font_family text not null default 'Tajawal';
alter table public.app_settings
  add column if not exists font_scale numeric(4, 2) not null default 1.00;
alter table public.app_settings
  add column if not exists font_size_preset text not null default 'medium';
alter table public.app_settings
  add column if not exists tier_color_intra text not null default '#FF6B35';
alter table public.app_settings
  add column if not exists tier_color_inter text not null default '#1B3A5C';
alter table public.app_settings
  add column if not exists tier_color_travel text not null default '#2D9CDB';
alter table public.app_settings
  add column if not exists admin_accent_color text not null default '#FF6B35';

-- Guarded constraints: re-running the migration must not raise duplicate_object.
do $$ begin
  alter table public.app_settings
    add constraint app_settings_font_scale_check check (font_scale between 0.80 and 1.60);
exception when duplicate_object then null; end $$;

do $$ begin
  alter table public.app_settings
    add constraint app_settings_font_size_preset_check
    check (font_size_preset in ('small', 'medium', 'large', 'xlarge'));
exception when duplicate_object then null; end $$;

-- ---------- remote feature flag ----------
insert into public.app_settings (key, value)
values ('use_new_shells', 'false'::jsonb)
on conflict (key) do nothing;
