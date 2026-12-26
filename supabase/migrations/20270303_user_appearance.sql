-- 20270303_user_appearance.sql — the theme a person picks is his, and it is
-- stored on his account, not on the row the admin publishes.
--
-- Why this exists.
--
-- The appearance picker in the app wrote its choice into `app_settings`
-- (key = 'theme'), which is the row the admin panel publishes for everybody.
-- That row's write policy is admin-only: `app_settings_admin_write` in
-- 20270103, and 20270248 keeps production's own `app_settings_public_write`
-- with `with check (false)`. So every tap by anybody who is not an admin was
-- refused by row level security, and the app said what had happened
-- («تم تغيير السمة على هذا الجهاز، لكن لم نحفظها للحساب») because the write
-- really had failed. The theme then lived only in the device's own storage.
--
-- A person's appearance is not a global setting: one rider who likes موكا must
-- not repaint the app for everyone, and his own choice must come back when he
-- signs in on another phone. That is a row per person, written by its owner.
--
-- `app_settings.theme` keeps its job unchanged: the default a fresh install
-- starts from before anyone has chosen. This table is only what the person
-- chose on top of it.
--
-- What is deliberately NOT here: `text_scale`. A readable text size depends on
-- the phone in the hand, and it stays device-local (see TextScalePreference).
-- The two things that should follow the account — which theme, and light / dark
-- / system — are the two columns below.
--
-- Re-running this file changes nothing: the table, the trigger and every policy
-- are created only when they are missing, or dropped and recreated.

create table if not exists public.user_appearance (
  user_id uuid primary key references public.users (id) on delete cascade,
  -- One of ThemeRegistry's ids ('green', 'mocha', 'olive', 'aubergine',
  -- 'stone'). No CHECK on purpose: a theme added to the app must not need a
  -- migration, and an id this build does not know already resolves to the
  -- default on the device instead of breaking a row.
  theme_id text not null,
  -- ThemeMode's three names. A CHECK here is safe: Flutter itself defines the
  -- set, and a fourth value would be a build the app cannot read.
  theme_mode text not null default 'system'
    check (theme_mode in ('light', 'dark', 'system')),
  updated_at timestamptz not null default now()
);

comment on table public.user_appearance is
  'The theme and light/dark choice a person made in the app, one row each. Written only by its owner (20270303).';
comment on column public.user_appearance.theme_id is
  'A ThemeRegistry id in the app. Unknown ids fall back to the default on the device, so this column needs no CHECK.';

-- `set_updated_at()` already exists (0001) and is what every other per-user
-- table uses, so a write that forgets the column still gets a true timestamp.
drop trigger if exists user_appearance_updated_at on public.user_appearance;
create trigger user_appearance_updated_at
  before update on public.user_appearance
  for each row execute function set_updated_at();

alter table public.user_appearance enable row level security;

-- One policy for all four verbs, scoped to the owner. The admin gets a read
-- policy of its own: support needs to see what a person reported seeing, and
-- nothing in the panel writes another person's appearance.
drop policy if exists "own appearance" on public.user_appearance;
create policy "own appearance" on public.user_appearance
  for all to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

drop policy if exists "admins read appearance" on public.user_appearance;
create policy "admins read appearance" on public.user_appearance
  for select to authenticated
  using (is_admin());

-- No anon grant: this row belongs to a signed-in person. A guest has no row to
-- write, which is why the app keeps saying the choice stayed on the device for
-- a guest instead of pretending it reached an account that does not exist.
grant select, insert, update, delete on public.user_appearance to authenticated, service_role;
