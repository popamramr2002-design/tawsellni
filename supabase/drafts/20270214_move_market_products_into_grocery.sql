-- ---------------------------------------------------------------------------
-- DRAFT — not applied. Step 1 of retiring the market flow: move the rows.
--
-- The owner kept «البقالة» and retired «طازة ماركت». The screen, its route and
-- `market_products` go, in that order, and this is the middle step: before
-- anything is dropped, the products that exist must exist somewhere.
--
-- WHAT THE REPO KNOWS
--   `0004_seed.sql` seeds 15 products across 5 categories
--   (vegetables, fruits, meat, poultry, groceries). That is what the repository
--   creates; the number in production is whatever the admin added since, and it
--   has to be counted there rather than assumed here.
--
-- WHAT THIS FILE DOES NOT DO
--   It does not drop `market_products`. Dropping the table is a separate
--   migration, after this one has run and its counts have been read.
--
-- SHAPE
--   market_products(category_id -> market_categories.slug, name, image_url,
--                   price, unit, discount, stock, active)
--   grocery_products(category_id -> grocery_categories.id, sku unique, name_ar,
--                    description, image_url, price, unit, stock, active)
--
--   The categories are two different tables with the same idea, so the move has
--   to carry the category across by slug, not by id. A product whose category
--   has no grocery twin would land in a NULL category, which `grocery_products`
--   does not allow — so this file creates the missing categories first rather
--   than dropping the product.
--
--   `discount` has no column in `grocery_products`. It is NOT silently dropped:
--   the price written is the price the customer was paying, i.e. the discounted
--   one, and the original is recorded in `description` so nothing is lost.
-- ---------------------------------------------------------------------------

begin;

-- 1. Every market category needs a grocery twin.
insert into public.grocery_categories (name_ar, slug, icon, sort_order)
select c.name_ar, c.slug, c.icon, c.sort_order
  from public.market_categories c
 where not exists (
   select 1 from public.grocery_categories g where g.slug = c.slug
 );

-- 2. The products, category by slug, with a sku derived from the old id so a
--    re-run maps the same row to the same row.
insert into public.grocery_products
  (category_id, sku, name_ar, description, image_url, price, unit, stock, active)
select
  g.id,
  'mkt-' || substr(p.id::text, 1, 8),
  p.name,
  case
    when p.discount > 0
      then 'منقول من طازة ماركت — كان عليه خصم ' || p.discount || '٪ والسعر المسجل هو سعر البيع'
    else 'منقول من طازة ماركت'
  end,
  p.image_url,
  case
    when p.discount > 0
      then round(p.price * (1 - p.discount / 100.0), 2)
    else p.price
  end,
  p.unit,
  p.stock,
  p.active
from public.market_products p
join public.market_categories mc on mc.id = p.category_id
join public.grocery_categories g on g.slug = mc.slug
where not exists (
  select 1 from public.grocery_products gp
   where gp.sku = 'mkt-' || substr(p.id::text, 1, 8)
);

-- 3. Say what happened, in the migration's own output, so the numbers are read
--    rather than assumed.
do $$
declare
  v_market  int;
  v_moved   int;
  v_left    int;
begin
  select count(*) into v_market from public.market_products;
  select count(*) into v_moved  from public.grocery_products where sku like 'mkt-%';
  v_left := v_market - v_moved;
  raise notice 'market_products: % rows; moved into grocery_products: %; left behind: %',
    v_market, v_moved, v_left;
  if v_left > 0 then
    raise warning 'These market products have no grocery twin and were NOT moved: %',
      (select string_agg(p.name, ', ') from public.market_products p
        where not exists (select 1 from public.grocery_products gp
                           where gp.sku = 'mkt-' || substr(p.id::text, 1, 8)));
  end if;
end $$;

commit;

-- After this runs, the next migration drops `market_products` — but only after
-- someone has read the NOTICE above and confirmed `left behind: 0`.
