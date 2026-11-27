-- verification for 0046 — admin 2FA storage
-- Every row must be OK. Read-only. The secret table must have no policies and
-- no client grant: that is the whole point of not putting the secret on users.
with checks(kind, name, ok) as (
  select 'column', 'users.two_factor_enabled',
    exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'users' and column_name = 'two_factor_enabled')
  union all select 'table', 'public.user_two_factor', to_regclass('public.user_two_factor') is not null
  union all select 'column', 'user_two_factor.recovery_codes',
    exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'user_two_factor' and column_name = 'recovery_codes')
  union all select 'rls', 'user_two_factor', exists (select 1 from pg_class where relname = 'user_two_factor' and relrowsecurity)
  union all select 'policy', 'user_two_factor has no policies',
    not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'user_two_factor')
  union all select 'grant', 'authenticated cannot read user_two_factor',
    not has_table_privilege('authenticated', 'public.user_two_factor', 'SELECT')
  union all select 'grant', 'anon cannot read user_two_factor',
    not has_table_privilege('anon', 'public.user_two_factor', 'SELECT')
  union all select 'function', 'admin_2fa_status()',
    exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'admin_2fa_status')
  union all select 'grant', 'authenticated can call admin_2fa_status',
    has_function_privilege('authenticated', 'public.admin_2fa_status()', 'EXECUTE')
  union all select 'trigger', 'user_two_factor_updated_at',
    exists (select 1 from pg_trigger where tgname = 'user_two_factor_updated_at')
)
select kind, name, ok, case when ok then 'OK' else 'MISSING' end as status
  from checks
 order by ok, kind, name;

select count(*) as twofa_rows
  from public.admin_2fa_status();
