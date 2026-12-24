-- 20270171_expire_stale_requests.sql
--
-- A ride nobody accepted sits in «الحالية» forever: requests from 22 December
-- are still `searching` today. From the customer's side that is a request that
-- might still be answered, so he waits; from the captain's side it is noise that
-- was never real. Nothing in the system ever closed it.
--
-- The window is a setting, not a constant: `app_settings.request_expiry_minutes`,
-- seeded at 120 (two hours). Zero or a missing row disables the sweep rather
-- than guessing a number.
--
-- An expired request is `cancelled` with `cancel_reason = 'no_captain'`, so the
-- customer is told «مفيش حد قبل طلبك» and can see the difference between "nobody
-- took it" and "I changed my mind". The reason is a column of its own because
-- the two are different stories and the card must be able to say which.

alter table public.requests
  add column if not exists cancel_reason text;

comment on column public.requests.cancel_reason is
  'Why the request closed when it was not the rider''s own cancel: no_captain means the expiry window passed with nobody accepting. Null for every other close.';

insert into public.app_settings (key, value)
values ('request_expiry_minutes', '120'::jsonb)
on conflict (key) do nothing;

create or replace function public.request_expiry_minutes() returns int
language sql stable security definer set search_path = public as $$
  select coalesce((value #>> '{}')::int, 120)
  from public.app_settings where key = 'request_expiry_minutes';
$$;

comment on function public.request_expiry_minutes() is
  'How long a ride stays open with nobody accepting before the sweep closes it. Seeded at 120 minutes.';

create or replace function public.expire_stale_requests() returns int
language plpgsql security definer set search_path = public as $$
declare
  v_minutes int;
  v_count   int := 0;
  r         record;
begin
  v_minutes := public.request_expiry_minutes();
  if v_minutes is null or v_minutes <= 0 then
    return 0;
  end if;

  for r in
    select id, rider_id
    from public.requests
    where status in ('searching', 'offered')
      and created_at < now() - make_interval(mins => v_minutes)
    for update skip locked
  loop
    update public.requests
       set status = 'cancelled',
           cancel_reason = 'no_captain'
     where id = r.id;

    if r.rider_id is not null then
      insert into public.notifications (user_id, title, body, payload)
      values (
        r.rider_id,
        'مفيش حد قبل طلبك',
        'ملقيناش كابتن يقبل طلبك في الوقت ده. جرّب تاني أو اختار وقت تاني.',
        jsonb_build_object('request_id', r.id, 'type', 'request_expired')
      );
    end if;

    v_count := v_count + 1;
  end loop;

  return v_count;
end $$;

comment on function public.expire_stale_requests() is
  'Closes rides that stayed searching/offered past app_settings.request_expiry_minutes, marks them no_captain and tells the rider. Scheduled every five minutes when pg_cron is installed.';

revoke all on function public.expire_stale_requests() from public, anon, authenticated;
revoke all on function public.request_expiry_minutes() from public, anon, authenticated;
grant execute on function public.request_expiry_minutes() to authenticated;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule(
      'expire-stale-requests',
      '*/5 * * * *',
      'select public.expire_stale_requests()'
    );
  end if;
end $$;
