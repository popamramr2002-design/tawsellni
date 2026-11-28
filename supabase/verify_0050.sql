-- Phase 12 Part G — structural verification for 0050.
-- Read-only. Every row must say OK.
with checks as (
  select * from (values
    ('function', 'place_grocery_order(jsonb,jsonb,text,text,text,text,timestamptz,text)',
      exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
               where n.nspname = 'public' and p.proname = 'place_grocery_order')),
    ('function', 'place_grocery_order is security definer',
      exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
               where n.nspname = 'public' and p.proname = 'place_grocery_order' and p.prosecdef)),
    ('grant', 'authenticated may place a grocery order',
      has_function_privilege('authenticated', 'public.place_grocery_order(jsonb,jsonb,text,text,text,text,timestamptz,text)', 'EXECUTE')),
    ('grant', 'anon may not place a grocery order',
      not has_function_privilege('anon', 'public.place_grocery_order(jsonb,jsonb,text,text,text,text,timestamptz,text)', 'EXECUTE'))
  ) as t(kind, name, ok)
)
select kind, name, ok, case when ok then 'OK' else 'MISSING' end as status
  from checks
 order by ok, kind, name;
