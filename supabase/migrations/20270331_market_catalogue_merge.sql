-- 20270331_market_catalogue_merge.sql — one catalogue, and it is the panel's
--
-- Measured 2026-12-26: the admin panel's «محلك» page writes market_products (15
-- rows) and market_categories (5), while the deployed app sells from
-- grocery_products (20 rows) and grocery_categories (6). Same names, different
-- prices — طماطم بلدي 18.50 in the app against 12.50 in the panel, أرز مصري 34
-- against 28, بطاطس 14 against 11, سكر 31 against 34 — and the two items a
-- customer actually bought (لبن طازج, عيش بلدي) do not exist in the panel's list
-- at all. Every price a customer pays is a value he cannot see or change.
--
-- The app reads grocery_*. So grocery_* is the catalogue, and the panel follows
-- it (patch 0012-mahallak-panel-reads-grocery.patch). This migration brings the
-- panel's rows across where the app is missing them.
--
-- Rules, from his instruction:
--   * where an item exists in both, the app's price wins — a price must not
--     change under a customer while he is asleep;
--   * nothing is deleted: market_products and market_categories stay as they are,
--     unread, until he decides they can go;
--   * where an item exists in neither, it is added to grocery_products so it is
--     in the one list he owns.
--
-- Categories do not line up: the panel groups by خضروات / فواكه / لحوم / دواجن /
-- بقالة, the app by خضار وفواكه / ألبان وبيض / مخبوزات / مشروبات / منظفات /
-- بقالة جافة. Mapping is by hand below, and لحوم ودواجن is created because the
-- app has no home for meat and the alternative would be filing لحمة كندوز under
-- بقالة جافة.

begin;

-- 1. A home for meat and poultry, if the app's list has none -------------------

insert into public.grocery_categories (slug, name_ar, icon, sort_order, active)
select 'meat', 'لحوم ودواجن', 'set_meal', 7, true
where not exists (select 1 from public.grocery_categories where name_ar = 'لحوم ودواجن');

-- 2. The panel's categories that the app does not have, by their mapped name ---
--    (only the two that are genuinely new; the rest map onto existing rows)

insert into public.grocery_categories (slug, name_ar, icon, sort_order, active)
select coalesce(nullif(mc.slug, ''), 'cat-' || left(mc.id::text, 8)),
       case mc.name
         when 'خضروات' then 'خضار وفواكه'
         when 'فواكه'  then 'خضار وفواكه'
         when 'لحوم'   then 'لحوم ودواجن'
         when 'دواجن'  then 'لحوم ودواجن'
         when 'بقالة'  then 'بقالة جافة'
         else mc.name
       end,
       'shopping_basket',
       90,
       false
  from public.market_categories mc
 where not exists (
   select 1 from public.grocery_categories gc
    where gc.name_ar = case mc.name
         when 'خضروات' then 'خضار وفواكه'
         when 'فواكه'  then 'خضار وفواكه'
         when 'لحوم'   then 'لحوم ودواجن'
         when 'دواجن'  then 'لحوم ودواجن'
         when 'بقالة'  then 'بقالة جافة'
         else mc.name
       end
 );

-- 3. The panel's products the app is missing ---------------------------------
--    Same name (trimmed) = same item: skipped, the app's row and price stay.

with mapped as (
  select mp.*,
         case mc.name
           when 'خضروات' then 'خضار وفواكه'
           when 'فواكه'  then 'خضار وفواكه'
           when 'لحوم'   then 'لحوم ودواجن'
           when 'دواجن'  then 'لحوم ودواجن'
           when 'بقالة'  then 'بقالة جافة'
           else mc.name
         end as cat_name
    from public.market_products mp
    left join public.market_categories mc on mc.id = mp.category_id
)
insert into public.grocery_products
  (category_id, sku, name_ar, description, image_url, price, unit, stock, active)
select gc.id,
       'mk-' || left(md5(m.name), 8),
       m.name,
       m.description,
       m.image_url,
       m.price,
       coalesce(nullif(m.unit, ''), 'كيلو'),
       coalesce(m.stock, 0),
       m.active
  from mapped m
  join public.grocery_categories gc on gc.name_ar = m.cat_name
 where not exists (
   select 1 from public.grocery_products gp
    where btrim(gp.name_ar) = btrim(m.name)
 )
   and not exists (
   select 1 from public.grocery_products gp
    where gp.sku = 'mk-' || left(md5(m.name), 8)
 );

-- 4. What the merge did, so it can be read back without guessing -------------

do $$
declare
  v_added  integer;
  v_kept   integer;
  v_total  integer;
begin
  select count(*) into v_total from public.grocery_products;
  select count(*) into v_added from public.grocery_products where sku like 'mk-%';
  select count(*) into v_kept
    from public.market_products mp
   where exists (select 1 from public.grocery_products gp
                  where btrim(gp.name_ar) = btrim(mp.name)
                    and gp.sku not like 'mk-%');
  raise notice 'grocery_products: % rows, % added from the panel, % panel rows kept the app price', v_total, v_added, v_kept;
end $$;

commit;

-- Rollback (by hand): delete the rows this added, nothing else.
--   delete from public.grocery_products where sku like 'mk-%';
--   delete from public.grocery_categories
--    where name_ar = 'لحوم ودواجن'
--      and not exists (select 1 from public.grocery_products p where p.category_id = grocery_categories.id);
