-- Phase A — Step 3: the fifteen payment methods become rows, so the dashboard can
-- switch one on or off without a release. The per-method boolean columns on
-- app_settings are the quick-read mirror the app already trusts for the manual
-- wallets (see 0018_wallet_manual_payments.sql).

create table if not exists public.payment_methods (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  name_ar text not null,
  name_en text not null,
  icon text not null default 'payments',
  kind text not null default 'wallet'
    check (kind in ('wallet', 'bank', 'card', 'cash', 'loyalty')),
  fee_percent numeric(5, 2) not null default 0,
  sort_order int not null default 0,
  active boolean not null default true,
  config jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists payment_methods_active_idx
  on public.payment_methods (active, sort_order);

drop trigger if exists payment_methods_updated_at on public.payment_methods;
create trigger payment_methods_updated_at
  before update on public.payment_methods
  for each row execute function set_updated_at();

alter table public.payment_methods enable row level security;

drop policy if exists "active payment methods readable" on public.payment_methods;
create policy "active payment methods readable" on public.payment_methods
  for select using (active = true);

drop policy if exists "admins manage payment methods" on public.payment_methods;
create policy "admins manage payment methods" on public.payment_methods
  for all using (is_admin()) with check (is_admin());

insert into public.payment_methods (code, name_ar, name_en, icon, kind, sort_order) values
  ('vodafone',   'فودافون كاش',   'Vodafone Cash',   'phone_iphone',  'wallet',  1),
  ('orange',     'أورنج كاش',     'Orange Cash',     'phone_iphone',  'wallet',  2),
  ('etisalat',   'اتصالات كاش',   'Etisalat Cash',   'phone_iphone',  'wallet',  3),
  ('we',         'وي كاش',        'WE Pay',          'phone_iphone',  'wallet',  4),
  ('instapay',   'إنستا باي',     'InstaPay',        'bolt',          'bank',    5),
  ('fawry',      'فوري',          'Fawry',           'storefront',    'cash',    6),
  ('visa',       'فيزا',          'Visa',            'credit_card',   'card',    7),
  ('mastercard', 'ماستركارد',     'Mastercard',      'credit_card',   'card',    8),
  ('meeza',      'ميزة',          'Meeza',           'credit_card',   'card',    9),
  ('apple',      'آبل باي',       'Apple Pay',       'phone_android', 'card',   10),
  ('google',     'جوجل باي',      'Google Pay',      'phone_android', 'card',   11),
  ('cash',       'كاش',           'Cash',            'payments',      'cash',   12),
  ('wallet',     'محفظة توصّلني', 'Tawsellni Wallet', 'account_balance_wallet', 'wallet', 13),
  ('valu',       'فاليو',         'ValU',            'schedule',      'loyalty', 14),
  ('points',     'نقاط المكافآت', 'Reward points',   'stars',         'loyalty', 15)
on conflict (code) do nothing;

-- ---------- quick-read mirror on app_settings ----------
alter table public.app_settings add column if not exists payment_vodafone boolean not null default true;
alter table public.app_settings add column if not exists payment_orange boolean not null default true;
alter table public.app_settings add column if not exists payment_etisalat boolean not null default true;
alter table public.app_settings add column if not exists payment_we boolean not null default true;
alter table public.app_settings add column if not exists payment_instapay boolean not null default true;
alter table public.app_settings add column if not exists payment_fawry boolean not null default true;
alter table public.app_settings add column if not exists payment_visa boolean not null default true;
alter table public.app_settings add column if not exists payment_mastercard boolean not null default true;
alter table public.app_settings add column if not exists payment_meeza boolean not null default true;
alter table public.app_settings add column if not exists payment_apple boolean not null default true;
alter table public.app_settings add column if not exists payment_google boolean not null default true;
alter table public.app_settings add column if not exists payment_cash boolean not null default true;
alter table public.app_settings add column if not exists payment_wallet boolean not null default true;
alter table public.app_settings add column if not exists payment_valu boolean not null default true;
alter table public.app_settings add column if not exists payment_points boolean not null default true;
