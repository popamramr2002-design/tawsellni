-- Admin dashboard and platform reports: one round-trip summary for the overview
-- screen and a daily series (trips, km, average price per km, money movements).

create or replace function public.admin_overview()
returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v jsonb;
begin
  if not is_admin() then
    raise exception 'not_admin' using errcode = '42501';
  end if;

  select jsonb_build_object(
    'riders', (select count(*) from users where role = 'rider'),
    'captains', (select count(*) from users where role = 'captain'),
    'open_requests', (select count(*) from requests where status in ('searching', 'offered')),
    'active_trips', (select count(*) from trips where completed_at is null),
    'pending_docs', (select count(*) from documents where status = 'pending'),
    'open_complaints', (select count(*) from complaints where status in ('open', 'under_review')),
    'pending_topups', (select count(*) from topup_requests where status = 'pending'),
    'pending_withdrawals', (select count(*) from withdrawal_requests where status = 'pending'),
    'pending_topups_amount', (select coalesce(sum(amount), 0) from topup_requests where status = 'pending'),
    'wallet_liability', (select coalesce(sum(balance), 0) from wallets),
    'trips_completed', (select count(*) from trips where completed_at is not null),
    'gross', (select coalesce(sum(final_price), 0) from trips where completed_at is not null),
    'commission', (select coalesce(sum(commission_amount), 0) from trips where completed_at is not null),
    'distance_km', (select coalesce(sum(distance_km), 0) from trips where completed_at is not null),
    'avg_per_km', (
      select case
               when coalesce(sum(distance_km), 0) > 0
               then round(coalesce(sum(final_price), 0) / sum(distance_km), 2)
               else 0
             end
        from trips where completed_at is not null
    ),
    'topups_today', (select coalesce(sum(amount), 0) from topup_requests
                      where status = 'approved' and reviewed_at >= current_date),
    'withdrawals_today', (select coalesce(sum(amount), 0) from withdrawal_requests
                           where status = 'approved' and reviewed_at >= current_date),
    'published_posts', (select count(*) from posts where published),
    'new_comments_today', (select count(*) from post_comments where created_at >= current_date)
  ) into v;

  return v;
end $$;

create or replace function public.platform_report(
  p_from timestamptz,
  p_to timestamptz
)
returns table (
  day date,
  trips bigint,
  distance_km numeric,
  gross numeric,
  commission numeric,
  new_riders bigint,
  new_captains bigint,
  topups numeric,
  withdrawals numeric
)
language plpgsql stable security definer set search_path = public as $$
begin
  if not is_admin() then
    raise exception 'not_admin' using errcode = '42501';
  end if;

  return query
  with days as (
    select generate_series(p_from::date, p_to::date, interval '1 day')::date as d
  ),
  trip_days as (
    select t.completed_at::date as d,
           count(*)::bigint as trips,
           coalesce(sum(t.distance_km), 0) as km,
           coalesce(sum(t.final_price), 0) as gross,
           coalesce(sum(t.commission_amount), 0) as commission
      from trips t
     where t.completed_at is not null
       and t.completed_at >= p_from
       and t.completed_at < p_to + interval '1 day'
     group by 1
  ),
  user_days as (
    select u.created_at::date as d,
           count(*) filter (where u.role = 'rider') as riders,
           count(*) filter (where u.role = 'captain') as captains
      from users u
     where u.created_at >= p_from
       and u.created_at < p_to + interval '1 day'
     group by 1
  ),
  money_days as (
    select m.d,
           coalesce(sum(m.topups), 0) as topups,
           coalesce(sum(m.withdrawals), 0) as withdrawals
      from (
        select reviewed_at::date as d, sum(amount) as topups, 0::numeric as withdrawals
          from topup_requests
         where status = 'approved' and reviewed_at >= p_from
           and reviewed_at < p_to + interval '1 day'
         group by 1
        union all
        select reviewed_at::date as d, 0::numeric as topups, sum(amount) as withdrawals
          from withdrawal_requests
         where status = 'approved' and reviewed_at >= p_from
           and reviewed_at < p_to + interval '1 day'
         group by 1
      ) m
     group by 1
  )
  select days.d,
         coalesce(t.trips, 0),
         coalesce(t.km, 0),
         coalesce(t.gross, 0),
         coalesce(t.commission, 0),
         coalesce(u.riders, 0),
         coalesce(u.captains, 0),
         coalesce(m.topups, 0),
         coalesce(m.withdrawals, 0)
    from days
    left join trip_days t on t.d = days.d
    left join user_days u on u.d = days.d
    left join money_days m on m.d = days.d
   order by days.d desc;
end $$;

grant execute on function public.admin_overview() to authenticated;
grant execute on function public.platform_report(timestamptz, timestamptz) to authenticated;
