-- 20270174_expiry_sweep_cadence.sql
--
-- «ياريت يكون اعداد للادمن» — how often the sweep looks is his to set, not a
-- constant in a cron line.
--
-- pg_cron fires on a fixed interval and cannot read a table, so the cron entry
-- stays at five minutes and the function decides whether this tick is a real
-- sweep: it returns immediately unless `request_expiry_sweep_minutes` has passed
-- since the last one, and records when it ran. Changing the setting from the
-- panel takes effect on the next tick, with nothing to reschedule.
--
-- Zero, a missing row, or a value that will not parse means "use 5", never "run
-- constantly" and never "never run": an expiry that silently stops is worse than
-- one that looks too often.

insert into public.app_settings (key, value)
values ('request_expiry_sweep_minutes', '5'::jsonb)
on conflict (key) do nothing;

insert into public.app_settings (key, value)
values ('request_expiry_last_sweep_at', 'null'::jsonb)
on conflict (key) do nothing;

create or replace function public.request_expiry_sweep_minutes() returns int
language sql stable security definer set search_path = public as $$
  select coalesce((
    select nullif((value #>> '{}')::int, 0)
      from public.app_settings where key = 'request_expiry_sweep_minutes'
  ), 5);
$$;

comment on function public.request_expiry_sweep_minutes() is
  'How often the expiry sweep is allowed to do real work. Seeded at 5 minutes; zero or a missing row falls back to 5, never to "never".';

create or replace function public.expire_stale_requests() returns int
language plpgsql security definer set search_path = public as $$
declare
  v_minutes int;
  v_every   int;
  v_last    timestamptz;
  v_count   int := 0;
  r         record;
begin
  v_minutes := public.request_expiry_minutes();
  if v_minutes is null or v_minutes <= 0 then
    return 0;
  end if;

  -- The cadence gate: a tick that arrives too soon does nothing and leaves the
  -- last-sweep stamp alone, so the next real sweep still counts from the last
  -- one that actually ran.
  v_every := public.request_expiry_sweep_minutes();
  select nullif((value #>> '{}'), '')::timestamptz
    into v_last
    from public.app_settings where key = 'request_expiry_last_sweep_at';
  if v_last is not null and v_last > now() - make_interval(mins => v_every) then
    return 0;
  end if;

  update public.app_settings
     set value = to_jsonb(now())
   where key = 'request_expiry_last_sweep_at';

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
  'Closes rides that stayed searching/offered past app_settings.request_expiry_minutes, marks them no_captain and tells the rider. Runs at most once per app_settings.request_expiry_sweep_minutes; the cron entry fires every five minutes and the function decides whether the tick is a real sweep.';

revoke all on function public.expire_stale_requests() from public, anon, authenticated;
revoke all on function public.request_expiry_sweep_minutes() from public, anon, authenticated;
