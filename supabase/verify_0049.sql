-- Phase 12 Part F follow-up — structural verification for 0049.
-- Read-only. Every row must say OK.
with checks as (
  select * from (values
    ('index', 'idx_grocery_products_description_trgm', to_regclass('public.idx_grocery_products_description_trgm') is not null),
    ('index', 'idx_grocery_products_description_trgm is gin',
      exists (select 1 from pg_index i
                join pg_class c on c.oid = i.indexrelid
                join pg_am am on am.oid = c.relam
               where c.relname = 'idx_grocery_products_description_trgm' and am.amname = 'gin')),
    ('index', 'idx_grocery_products_description_trgm is on description',
      exists (select 1 from pg_index i
                join pg_class c on c.oid = i.indexrelid
               where c.relname = 'idx_grocery_products_description_trgm'
                 and pg_get_indexdef(i.indexrelid) like '%gin_trgm_ops%')),
    ('index', 'idx_grocery_orders_coupon_code', to_regclass('public.idx_grocery_orders_coupon_code') is not null),
    ('index', 'idx_grocery_orders_coupon_code is on upper(coupon_code)',
      exists (select 1 from pg_index i
                join pg_class c on c.oid = i.indexrelid
               where c.relname = 'idx_grocery_orders_coupon_code'
                 and pg_get_indexdef(i.indexrelid) like '%upper(coupon_code)%'))
  ) as t(kind, name, ok)
)
select kind, name, ok, case when ok then 'OK' else 'MISSING' end as status
  from checks
 order by ok, kind, name;
