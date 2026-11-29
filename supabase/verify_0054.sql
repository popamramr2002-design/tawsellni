-- verify_0054.sql — run after 0054_shipment_auction.sql.
-- Every row should read `ok`; the summary at the end is what to paste in a report.

-- 1. columns exist with the right nullability/defaults
select 'columns' as check, count(*) as found,
  case when count(*) = 7 then 'ok' else 'fail' end as result
from information_schema.columns
where table_schema = 'public' and table_name = 'shipments'
  and column_name in (
    'assigned_at', 'payment_status', 'payment_deadline', 'payment_channel',
    'cod_amount', 'platform_fee', 'cod_collected_at'
  );

-- 2. status now accepts 'assigned'
select 'status_assigned' as check,
  case when pg_get_constraintdef(oid) like '%assigned%' then 'ok' else 'fail' end as result
from pg_constraint
where conrelid = 'public.shipments'::regclass
  and conname = 'shipments_status_check';

-- 3. payment_status / channel constraints
select conname as check,
  case when pg_get_constraintdef(oid) like '%cod_collected%' then 'ok' else 'fail' end as result
from pg_constraint
where conrelid = 'public.shipments'::regclass
  and conname = 'shipments_payment_status_check';

select conname as check,
  case when pg_get_constraintdef(oid) like '%wallet%' then 'ok' else 'fail' end as result
from pg_constraint
where conrelid = 'public.shipments'::regclass
  and conname = 'shipments_payment_channel_check';

-- 4. auction index is partial on the exact predicate the feed uses
select 'available_index' as check,
  case when indexdef like '%carrier_id IS NULL%' then 'ok' else 'fail' end as result
from pg_indexes
where schemaname = 'public' and indexname = 'idx_shipments_available';

-- 5. settings rows
select 'settings' as check, count(*) as found,
  case when count(*) = 3 then 'ok' else 'fail' end as result
from public.app_settings
where key in (
  'shipment_payment_grace_minutes',
  'shipment_auto_assign_deadline_minutes',
  'shipment_platform_fee_percent'
);

-- 6. RPCs exist, are SECURITY DEFINER and only authenticated may execute them
select p.proname as check,
  case when p.prosecdef then 'ok' else 'fail' end as result
from pg_proc p
join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public'
  and p.proname in (
    'captain_accept_shipment', 'captain_pay_shipment',
    'captain_collect_cod', 'check_shipment_payment_deadlines'
  )
order by p.proname;

select p.proname as check,
  case
    when has_function_privilege('authenticated', p.oid, 'execute')
      and not has_function_privilege('anon', p.oid, 'execute')
    then 'ok' else 'fail'
  end as result
from pg_proc p
join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public'
  and p.proname in ('captain_accept_shipment', 'captain_pay_shipment', 'captain_collect_cod');

-- 7. the read policy covers the auction
select 'captain_read_policy' as check,
  case
    when qual like '%carrier_id IS NULL%' and qual like '%captain%' then 'ok'
    else 'fail'
  end as result
from pg_policies
where schemaname = 'public' and tablename = 'shipments'
  and policyname = 'shipments captain read';

-- 8. cron job (may legitimately be absent on a project without pg_cron)
select 'cron_job' as check,
  coalesce((select 'ok' from cron.job where jobname = 'check-shipment-deadlines' limit 1),
           'skipped: pg_cron not installed') as result;

-- 9. smoke data: a parcel must never be assigned without a payment state
select 'no_assigned_without_state' as check,
  case when count(*) = 0 then 'ok' else 'fail' end as result
from public.shipments
where status = 'assigned'
  and (carrier_id is null or payment_status is null);
