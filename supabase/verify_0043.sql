-- verification for 0043 — female-driver enforcement (DEBT-033)
-- Every row must be OK. Read-only.
with checks(kind, name, ok) as (
  select 'function', 'captain_accept_request: exactly one overload',
    (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
      where n.nspname = 'public' and p.proname = 'captain_accept_request') = 1
  union all select 'function', 'captain_accept_request(uuid,numeric) returns trips',
    exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
             where n.nspname = 'public' and p.proname = 'captain_accept_request'
               and pg_get_function_identity_arguments(p.oid) = 'p_request_id uuid, p_price numeric'
               and pg_get_function_result(p.oid) = 'trips')
  union all select 'function', 'captain_accept_request: female_driver_required branch',
    exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
             where n.nspname = 'public' and p.proname = 'captain_accept_request'
               and p.prosrc like '%female_driver_required%'
               and p.prosrc like '%female_driver_only%')
  union all select 'function', 'captain_accept_request: still SECURITY DEFINER',
    exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
             where n.nspname = 'public' and p.proname = 'captain_accept_request' and p.prosecdef)
  union all select 'grant', 'authenticated can execute captain_accept_request',
    has_function_privilege('authenticated', 'public.captain_accept_request(uuid, numeric)', 'EXECUTE')
)
select kind, name, ok, case when ok then 'OK' else 'MISSING' end as status
  from checks
 order by ok, kind, name;
