-- Phase 12 Part F follow-up — structural verification for 0047.
-- Read-only. Every row must say OK; the last result set is the grid.
with checks as (
  select * from (values
    ('column', 'user_two_factor.failed_attempts',
      exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'user_two_factor' and column_name = 'failed_attempts')),
    ('column', 'user_two_factor.locked_until',
      exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'user_two_factor' and column_name = 'locked_until')),
    ('column', 'user_two_factor.last_step',
      exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'user_two_factor' and column_name = 'last_step')),
    ('function', 'is_admin_role()',
      exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'is_admin_role')),
    ('function', 'is_admin() reads user_two_factor',
      exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
               where n.nspname = 'public' and p.proname = 'is_admin' and p.prosrc like '%user_two_factor%')),
    ('function', 'admin_2fa_begin()',
      exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'admin_2fa_begin')),
    ('function', 'admin_2fa_confirm(text)',
      exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'admin_2fa_confirm')),
    ('function', 'admin_2fa_verify(text)',
      exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'admin_2fa_verify')),
    ('function', 'admin_2fa_disable(text)',
      exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'admin_2fa_disable')),
    ('function', 'admin_2fa_status() returns 3 columns',
      (select count(*) from information_schema.parameters
        where specific_schema = 'public' and specific_name like 'admin_2fa_status%') = 3),
    ('grant', 'authenticated may verify', has_function_privilege('authenticated', 'public.admin_2fa_verify(text)', 'EXECUTE')),
    ('grant', 'anon cannot verify', not has_function_privilege('anon', 'public.admin_2fa_verify(text)', 'EXECUTE')),
    ('grant', 'authenticated cannot run _totp_at', not has_function_privilege('authenticated', 'public._totp_at(bytea,bigint)', 'EXECUTE')),
    ('grant', 'authenticated cannot read the secret table',
      not has_table_privilege('authenticated', 'public.user_two_factor', 'SELECT')),
    ('policy', 'user_two_factor still has no policies',
      not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'user_two_factor')),
    ('extension', 'pgcrypto is installed',
      exists (select 1 from pg_extension where extname = 'pgcrypto')),
    ('totp', 'RFC 6238 vector: GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ @ step 1 = 287082',
      public._totp_at(public._base32_decode('GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ'), 1) = '287082'),
    ('totp', 'RFC 6238 vector: same secret @ step 37037036 = 081804',
      public._totp_at(public._base32_decode('GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ'), 37037036) = '081804'),
    ('totp', 'base32 round-trip of 20 bytes is 32 chars',
      length(public._base32(decode('3132333435363738393031323334353637383930', 'hex'))) = 32)
  ) as t(kind, name, ok)
)
select kind, name, ok, case when ok then 'OK' else 'MISSING' end as status
  from checks
 order by ok, kind, name;
