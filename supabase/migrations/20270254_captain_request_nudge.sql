-- 20270254_captain_request_nudge.sql
--
-- «الطلب يتكرر كل ١٠ ثواني، وبعد دقيقتين لو محدش قبل، نقول للعميل زوّد السعر.»
--
-- The captain's half of that (the repeat) is in the app and reads
-- `captain_alert_repeat_seconds` from this table. This is the customer's half:
-- after `captain_alert_nudge_minutes` with nobody accepting, the rider is told
-- once that the price is what is holding his request, and can raise it.
--
-- Both windows are panel settings, never constants. Zero or a missing row turns
-- the nudge off rather than guessing a number, the same way
-- `request_expiry_minutes` behaves.
--
-- APPLIED TO PRODUCTION on 2026-12-25 before this file rode `main`, because
-- the replay fingerprint is taken from production: the record has to describe
-- the database that serves customers before the check can compare them. The
-- cron row was read back from `cron.job` (jobid 17, '* * * * *', active), not
-- assumed from the schedule call.

begin;

insert into public.app_settings (key, value, category)
values ('captain_alert_repeat_seconds', '10'::jsonb, 'captain')
on conflict (key) do nothing;

insert into public.app_settings (key, value, category)
values ('captain_alert_nudge_minutes', '2'::jsonb, 'captain')
on conflict (key) do nothing;

alter table public.requests
  add column if not exists price_nudged_at timestamptz;

comment on column public.requests.price_nudged_at is
  'When the rider was told his price is what is holding the request. Null = not told yet; one nudge per request.';

create or replace function public.request_nudge_minutes() returns int
language sql stable security definer set search_path = public as $$
  select coalesce((value #>> '{}')::int, 2)
  from public.app_settings where key = 'captain_alert_nudge_minutes';
$$;

comment on function public.request_nudge_minutes() is
  'How long a request waits with nobody accepting before the rider is nudged to raise the price. Seeded at 2 minutes; zero disables it.';

create or replace function public.nudge_unanswered_requests() returns int
language plpgsql security definer set search_path = public as $$
declare
  v_minutes int;
  v_count   int := 0;
  r         record;
begin
  v_minutes := public.request_nudge_minutes();
  if v_minutes is null or v_minutes <= 0 then
    return 0;
  end if;

  for r in
    select id, rider_id, coalesce(nullif(rider_price, 0), suggested_price) as price
    from public.requests
    where status in ('searching', 'offered')
      and price_nudged_at is null
      and created_at < now() - make_interval(mins => v_minutes)
    for update skip locked
  loop
    update public.requests
       set price_nudged_at = now()
     where id = r.id;

    if r.rider_id is not null then
      insert into public.notifications (user_id, title, body, payload)
      values (
        r.rider_id,
        'مفيش كابتن قبل طلبك لسه',
        'السعر اللي حاطه هو اللي مأخّر الطلب. لو تقدر تزوّده شوية، هتلاقي كابتن أسرع.',
        jsonb_build_object('request_id', r.id, 'type', 'price_nudge', 'price', r.price)
      );
    end if;

    v_count := v_count + 1;
  end loop;

  return v_count;
end $$;

comment on function public.nudge_unanswered_requests() is
  'Tells the rider once, after app_settings.captain_alert_nudge_minutes, that his price is what is holding the request. Scheduled every minute when pg_cron is installed.';

revoke all on function public.nudge_unanswered_requests() from public, anon, authenticated;
revoke all on function public.request_nudge_minutes() from public, anon, authenticated;
grant execute on function public.request_nudge_minutes() to authenticated;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule(
      'nudge-unanswered-requests',
      '* * * * *',
      'select public.nudge_unanswered_requests()'
    );
  end if;
end $$;

commit;
