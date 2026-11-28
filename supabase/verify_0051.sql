-- Phase 12 Part G — structural verification for 0051.
-- Read-only. Every row must say OK.
with checks as (
  select * from (values
    ('realtime', 'offers is in the supabase_realtime publication',
      exists (select 1 from pg_publication_tables
               where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'offers')),
    ('realtime', 'offers has REPLICA IDENTITY FULL',
      exists (select 1 from pg_class c join pg_namespace n on n.oid = c.relnamespace
               where n.nspname = 'public' and c.relname = 'offers' and c.relreplident = 'f')),
    ('realtime', 'requests is still published',
      exists (select 1 from pg_publication_tables
               where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'requests')),
    ('realtime', 'grocery_orders is still published',
      exists (select 1 from pg_publication_tables
               where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'grocery_orders'))
  ) as t(kind, name, ok)
)
select kind, name, ok, case when ok then 'OK' else 'MISSING' end as status
  from checks
 order by ok, kind, name;
