-- 20270390_captain_switchable_services.sql — the panel decides which services a
-- captain may switch, and the screen shows what the panel says.
--
-- The settings screen had two switches typed into Dart — delivery and school —
-- so a captain could not turn off freight, kitchen delivery or the market, and a
-- service added to the platform next month would have had no switch at all. A
-- list of codes in Dart is the duplicate source the whole sweep exists to remove:
-- the panel owns what exists, and the screen reads it.
--
-- `switchable = false` means "not a captain's choice": the service is on for
-- everyone and the stored row is ignored, because taking a switch off the screen
-- while a captain still has it turned off would leave him silently stuck on a
-- service he cannot re-enable. His row is kept, so turning the service
-- switchable again restores his own choice rather than the admin's.

create table if not exists public.captain_switchable_services (
  code       text primary key,
  label_ar   text not null,
  sort_order int  not null default 0,
  switchable boolean not null default true,
  updated_at timestamptz not null default now()
);

comment on table public.captain_switchable_services is
  'The services a captain may switch on or off, owned by the admin panel. `switchable = false` keeps the service on for everyone and ignores the stored per-captain row, so removing a switch never leaves a captain stuck.';

comment on column public.captain_switchable_services.switchable is
  'false = on for everyone, no switch shown. true = each captain decides.';

alter table public.captain_switchable_services enable row level security;

drop policy if exists captain_switchable_services_read on public.captain_switchable_services;
create policy captain_switchable_services_read on public.captain_switchable_services
  for select to authenticated using (true);

drop policy if exists captain_switchable_services_admin on public.captain_switchable_services;
create policy captain_switchable_services_admin on public.captain_switchable_services
  for all to authenticated using (public.is_admin()) with check (public.is_admin());

-- Day one changes nothing for anybody: the four codes the dispatchers already
-- read, plus `school`, which is switch-only and enforced in `accept_school_line`.
insert into public.captain_switchable_services (code, label_ar, sort_order)
values
  ('ride',             'توصيل الركاب',      10),
  ('freight',          'شحن وطرود',          20),
  ('kitchen_delivery', 'توصيل طلبات المطابخ', 30),
  ('market',           'بقالة ومحل',         40),
  ('school',           'النقل المدرسي',      50)
on conflict (code) do nothing;

-- ── The predicate, now aware of the panel's list ───────────────────────────
-- Same answer as 20270375 for every service that is switchable, and `true` for a
-- service the panel took off the list, whatever the captain stored.
create or replace function public.captain_service_enabled(p_user uuid, p_service text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select case
    when p_service is null then true
    when exists (
      select 1 from public.captain_switchable_services s
       where s.code = p_service and not s.switchable
    ) then true
    else coalesce((
      select s.enabled
        from public.captain_service_switches s
       where s.user_id = p_user
         and s.service_code = p_service
    ), true)
  end;
$$;

comment on function public.captain_service_enabled(uuid, text) is
  'Whether a captain wants work for a service. A service the panel marked not switchable is on for everyone; otherwise no row means yes, so adding a service cannot silently empty its pool.';

revoke all on function public.captain_service_enabled(uuid, text) from public, anon;
grant execute on function public.captain_service_enabled(uuid, text) to authenticated;

-- ── What the captain's screen shows ────────────────────────────────────────
-- One call, one list, in the panel's order, with his own state on each row. The
-- screen draws what this returns and knows no service codes of its own.
create or replace function public.my_captain_services()
returns table (code text, label_ar text, sort_order int, enabled boolean)
language sql
stable
security definer
set search_path = public
as $$
  select s.code,
         s.label_ar,
         s.sort_order,
         public.captain_service_enabled(auth.uid(), s.code) as enabled
    from public.captain_switchable_services s
   where s.switchable
   order by s.sort_order, s.code;
$$;

comment on function public.my_captain_services() is
  'The services this captain may switch, in the panel''s order, each with his current state. The settings screen renders this and holds no list of its own.';

revoke all on function public.my_captain_services() from public, anon;
grant execute on function public.my_captain_services() to authenticated;
