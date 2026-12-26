-- Verify 0038_admin_media.sql — every row must report OK.
with checks as (
  select 'bucket service-images' as check_name,
         exists (select 1 from storage.buckets where id = 'service-images' and public) as ok
  union all
  select 'bucket vehicle-images',
         exists (select 1 from storage.buckets where id = 'vehicle-images' and public)
  union all
  select 'bucket school-logos',
         exists (select 1 from storage.buckets where id = 'school-logos' and public)
  union all
  select 'bucket size limit 15MB',
         -- 0038 created these at 2 MB; 20270320 raised every photo bucket to 15 MB
         -- so a camera photo fits without being shrunk.
         (select bool_and(file_size_limit = 15728640) from storage.buckets
           where id in ('service-images', 'vehicle-images', 'school-logos'))
  union all
  select 'policy service images write',
         exists (select 1 from pg_policies where schemaname = 'storage' and tablename = 'objects'
                  and policyname = 'admin service images write')
  union all
  select 'policy vehicle images write',
         exists (select 1 from pg_policies where schemaname = 'storage' and tablename = 'objects'
                  and policyname = 'admin vehicle images write')
  union all
  select 'policy school logos write',
         exists (select 1 from pg_policies where schemaname = 'storage' and tablename = 'objects'
                  and policyname = 'admin school logos write')
  union all
  select 'policy public read on all three',
         (select count(*) = 3 from pg_policies where schemaname = 'storage' and tablename = 'objects'
            and policyname in ('service images public read', 'vehicle images public read', 'school logos public read'))
  union all
  select 'unique index idx_services_name_ar',
         exists (select 1 from pg_indexes where schemaname = 'public' and indexname = 'idx_services_name_ar')
  union all
  select 'promo_codes.usage_limit exists',
         exists (select 1 from information_schema.columns
                  where table_schema = 'public' and table_name = 'promo_codes' and column_name = 'usage_limit')
  union all
  select 'promo_codes.applicable_to exists',
         exists (select 1 from information_schema.columns
                  where table_schema = 'public' and table_name = 'promo_codes' and column_name = 'applicable_to')
  union all
  select 'applicable_to default all',
         coalesce((select column_default = '''all''::text' from information_schema.columns
                    where table_schema = 'public' and table_name = 'promo_codes'
                      and column_name = 'applicable_to'), false)
  union all
  select 'validate_promo enforces usage limit',
         coalesce((select pg_get_functiondef(oid) like '%usage_limit%'
                     from pg_proc where proname = 'validate_promo'), false)
  union all
  select 'validate_promo enforces applicability',
         coalesce((select pg_get_functiondef(oid) like '%applicable_to%'
                     from pg_proc where proname = 'validate_promo'), false)
  union all
  select 'schema_migrations has 0038',
         exists (select 1 from supabase_migrations.schema_migrations where version = '0038')
)
select check_name, case when ok then 'OK' else 'FAIL' end as result
from checks
order by result desc, check_name;
