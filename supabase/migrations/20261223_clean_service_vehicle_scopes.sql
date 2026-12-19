-- Clean the fare-row vehicle lists so each scope (inside / outside the city)
-- holds only real vehicle names. Older saves leaked the full option key
-- (`inside_city:موتوسيكل`) into `variants`; the app reads that entry as a
-- nameless card and the admin shows it as a duplicate of the motorbike.
-- Safe to re-run. Does not delete any service or fare row.

update public.service_types st
   set variants = coalesce((
         select jsonb_agg(to_jsonb(v.name) order by v.first_pos)
           from (
             select btrim(value) as name, min(ord) as first_pos
               from jsonb_array_elements_text(coalesce(st.variants, '[]'::jsonb)) with ordinality as t(value, ord)
              where btrim(value) <> ''
                and position(':' in value) = 0
              group by btrim(value)
           ) v
       ), '[]'::jsonb),
       updated_at = now()
 where exists (
   select 1
     from jsonb_array_elements_text(coalesce(st.variants, '[]'::jsonb)) as old(value)
    where position(':' in old.value) > 0
 );

-- The motorbike must be offered both inside and outside the city for ride
-- (the admin can still hide it per scope from /services).
update public.service_types
   set variants = to_jsonb(array_append(
         array(select jsonb_array_elements_text(coalesce(variants, '[]'::jsonb))),
         'موتوسيكل'
       )),
       updated_at = now()
 where code in ('inside_city', 'intercity')
   and not exists (
     select 1
       from jsonb_array_elements_text(coalesce(variants, '[]'::jsonb)) as old(value)
      where btrim(old.value) = 'موتوسيكل'
   );
