-- Phase 12 Part F follow-up — structural verification for 0048.
-- Read-only. Every row must say OK.
with checks as (
  select * from (values
    ('column', 'users.deleted_at',
      exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'users' and column_name = 'deleted_at')),
    ('column', 'users.deletion_reason',
      exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'users' and column_name = 'deletion_reason')),
    ('index', 'users_deleted_at_idx', to_regclass('public.users_deleted_at_idx') is not null),
    ('function', 'delete_my_account(text)',
      exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'delete_my_account')),
    ('function', 'admin_restore_account(uuid)',
      exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'admin_restore_account')),
    ('function', 'purge_deleted_accounts(int)',
      exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'purge_deleted_accounts')),
    ('function', 'delete_my_account takes no user id',
      exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
               where n.nspname = 'public' and p.proname = 'delete_my_account'
                 and pg_get_function_arguments(p.oid) = 'p_reason text DEFAULT NULL::text')),
    ('function', 'delete_my_account ends sessions',
      exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
               where n.nspname = 'public' and p.proname = 'delete_my_account' and p.prosrc like '%auth.sessions%')),
    ('function', 'delete_my_account bans the auth user',
      exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
               where n.nspname = 'public' and p.proname = 'delete_my_account' and p.prosrc like '%banned_until%')),
    ('grant', 'authenticated may delete themselves', has_function_privilege('authenticated', 'public.delete_my_account(text)', 'EXECUTE')),
    ('grant', 'anon may not delete anyone', not has_function_privilege('anon', 'public.delete_my_account(text)', 'EXECUTE')),
    ('grant', 'authenticated may not purge', not has_function_privilege('authenticated', 'public.purge_deleted_accounts(int)', 'EXECUTE')),
    ('grant', 'anon may not purge', not has_function_privilege('anon', 'public.purge_deleted_accounts(int)', 'EXECUTE'))
  ) as t(kind, name, ok)
)
select kind, name, ok, case when ok then 'OK' else 'MISSING' end as status
  from checks
 order by ok, kind, name;
