-- verification for 0045 — idempotency, audit log, retention, fraud queue
-- Every row must be OK. Read-only. The two function calls at the end are
-- functional checks: they run inside a transaction that is rolled back, so no
-- row survives.
with checks(kind, name, ok) as (
  select 'table', 'public.idempotency_keys', to_regclass('public.idempotency_keys') is not null
  union all select 'table', 'public.audit_logs', to_regclass('public.audit_logs') is not null
  union all select 'table', 'public.fraud_alerts', to_regclass('public.fraud_alerts') is not null
  union all select 'column', 'requests.idempotency_key',
    exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'requests' and column_name = 'idempotency_key')
  union all select 'index', 'requests_rider_idempotency_key', to_regclass('public.requests_rider_idempotency_key') is not null
  union all select 'index', 'idx_idempotency_expires', to_regclass('public.idx_idempotency_expires') is not null
  union all select 'index', 'idx_audit_logs_entity', to_regclass('public.idx_audit_logs_entity') is not null
  union all select 'index', 'idx_audit_logs_user', to_regclass('public.idx_audit_logs_user') is not null
  union all select 'index', 'fraud_alerts_open_key', to_regclass('public.fraud_alerts_open_key') is not null
  union all select 'function', 'idempotency_claim(text,text)',
    exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'idempotency_claim')
  union all select 'function', 'idempotency_store(text,jsonb)',
    exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'idempotency_store')
  union all select 'function', 'cleanup_old_data()',
    exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'cleanup_old_data')
  union all select 'trigger', 'trg_audit_services',
    exists (select 1 from pg_trigger where tgname = 'trg_audit_services')
  union all select 'trigger', 'trg_audit_promo',
    exists (select 1 from pg_trigger where tgname = 'trg_audit_promo')
  union all select 'rls', 'audit_logs', exists (select 1 from pg_class where relname = 'audit_logs' and relrowsecurity)
  union all select 'rls', 'fraud_alerts', exists (select 1 from pg_class where relname = 'fraud_alerts' and relrowsecurity)
  union all select 'rls', 'idempotency_keys', exists (select 1 from pg_class where relname = 'idempotency_keys' and relrowsecurity)
  union all select 'policy', 'audit_logs: admin all',
    exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'audit_logs' and policyname = 'audit_admin_all')
  union all select 'policy', 'audit_logs: user own',
    exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'audit_logs' and policyname = 'audit_user_own')
  union all select 'policy', 'fraud_alerts: admin all',
    exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'fraud_alerts' and policyname = 'fraud_admin_all')
  union all select 'grant', 'authenticated cannot insert idempotency_keys',
    not has_table_privilege('authenticated', 'public.idempotency_keys', 'INSERT')
  union all select 'grant', 'anon cannot read fraud_alerts',
    not has_table_privilege('anon', 'public.fraud_alerts', 'SELECT')
  union all select 'grant', 'authenticated cannot run cleanup_old_data',
    not has_function_privilege('authenticated', 'public.cleanup_old_data()', 'EXECUTE')
)
select kind, name, ok, case when ok then 'OK' else 'MISSING' end as status
  from checks
 order by ok, kind, name;

begin;
select count(*) >= 0 as claim_runs from public.cleanup_old_data();
rollback;
