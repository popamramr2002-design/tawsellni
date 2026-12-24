-- client_errors: what actually failed for a customer, with no customer in it.
--
-- Tonight a guest opened a kitchen page and read «تعذّر التحميل — خطأ في الخادم»
-- because a query asked for a column the table does not have (PostgREST 42703).
-- Nothing recorded it. This table is the smallest thing that would have: one row
-- per distinct failure, with the code, the screen, and the column or function
-- that failed.
--
-- What it deliberately does NOT store: phone numbers, names, addresses, order
-- ids, document urls, or any text a person typed. The function below takes five
-- fixed fields and nothing else, and it rewrites anything that looks like a phone
-- number before it writes. A log that quietly collects identity is a liability,
-- not an instrument.

create table if not exists public.client_errors (
  id bigint generated always as identity primary key,
  -- What failed.
  screen text not null,
  kind text not null default 'request',
  target text not null,
  code text not null,
  -- Where it came from. `app_version` is the only build-level fact kept.
  app_version text not null default '',
  -- How often, and when it started and last happened.
  occurrences integer not null default 1,
  first_seen timestamptz not null default now(),
  last_seen timestamptz not null default now(),
  constraint client_errors_kind_check check (kind in ('request', 'rpc', 'realtime', 'other')),
  constraint client_errors_one_row_per_failure unique (screen, kind, target, code)
);

comment on table public.client_errors is
  'فشل الطلبات زي ما حصل عند العميل: الشاشة، والكود، والعمود أو الدالة. مفيهاش بيانات شخص.';

create index if not exists client_errors_last_seen_idx on public.client_errors (last_seen desc);

alter table public.client_errors enable row level security;

-- The app writes as a guest or as a signed-in user; only the panel reads.
drop policy if exists "client errors readable by admins" on public.client_errors;
create policy "client errors readable by admins" on public.client_errors
  for select using (public.is_admin());

drop policy if exists "client errors writable by anyone" on public.client_errors;
create policy "client errors writable by anyone" on public.client_errors
  for insert with check (true);

drop policy if exists "client errors updatable by anyone" on public.client_errors;
create policy "client errors updatable by anyone" on public.client_errors
  for update using (true) with check (true);

/**
 * Records one failure. The five arguments are the whole payload.
 *
 * p_screen       the screen the person was on, e.g. 'kitchen_screen'
 * p_kind         'request' | 'rpc' | 'realtime' | 'other'
 * p_target       the table and columns, or the function name
 * p_code         the database code, e.g. '42703' or 'PGRST205'
 * p_app_version  the build the person was running
 *
 * Nothing here accepts a message body, a row id, a phone number or a name, and
 * anything that looks like a phone number is replaced before the write.
 */
create or replace function public.log_client_error(
  p_screen text,
  p_kind text,
  p_target text,
  p_code text,
  p_app_version text default ''
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_screen text;
  v_kind text;
  v_target text;
  v_code text;
  v_version text;
begin
  v_screen := left(coalesce(nullif(btrim(p_screen), ''), 'unknown'), 120);
  v_kind := case when p_kind in ('request', 'rpc', 'realtime', 'other') then p_kind else 'other' end;
  v_target := left(coalesce(nullif(btrim(p_target), ''), 'unknown'), 200);
  v_code := left(coalesce(nullif(btrim(p_code), ''), 'unknown'), 40);
  v_version := left(coalesce(btrim(p_app_version), ''), 40);

  -- A phone number, an order id or a long digit run has no place in a log.
  v_target := regexp_replace(v_target, '[0-9]{6,}', '#', 'g');
  v_screen := regexp_replace(v_screen, '[0-9]{6,}', '#', 'g');

  insert into public.client_errors (screen, kind, target, code, app_version)
  values (v_screen, v_kind, v_target, v_code, v_version)
  on conflict (screen, kind, target, code) do update
    set occurrences = public.client_errors.occurrences + 1,
        last_seen = now();
end;
$$;

comment on function public.log_client_error(text, text, text, text, text) is
  'تسجيل فشل طلب: الشاشة، النوع، العمود أو الدالة، الكود، إصدار التطبيق. مفيش بيانات شخص.';

revoke all on function public.log_client_error(text, text, text, text, text) from public;
grant execute on function public.log_client_error(text, text, text, text, text)
  to anon, authenticated;
