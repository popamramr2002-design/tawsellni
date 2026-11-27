-- Tawsellni — seed data (Egypt / Cairo & Giza, EGP)

insert into cities (name, currency) values ('القاهرة', 'EGP'), ('الجيزة', 'EGP')
on conflict do nothing;

insert into levels (name, min_trips, max_complaints, commission_discount, sort) values
  ('مبتدئ', 0,   1000, 0,  1),
  ('برونزي', 25,  12,  3,  2),
  ('فضي',    60,   8,  5,  3),
  ('ذهبي',   120,  5,  8,  4),
  ('ماسي',   220,  2, 12,  5)
on conflict do nothing;

insert into service_types (code, name, icon, base_fare, per_km, per_min, min_fare, scope, variants, sort_order) values
  ('inside_city', 'داخل المدينة',        'location_city', 12, 6.5, 1.0, 25,  'inside_city',
   array['تروسيكل','ربع نقل','نص نقل','فان'], 1),
  ('intercity',   'خارج المدينة',        'map',           30, 9.0, 1.2, 90,  'intercity', '{}', 2),
  ('freight',     'شحن ونقل',            'local_shipping',40, 11.0, 1.2, 150,'freight',
   array['ربع نقل','نص نقل','فان'], 3),
  ('parcel',      'طرود',                'inventory_2',   15, 7.0, 0.8, 30,  'parcel', '{}', 4),
  ('market',      'ماركت طازة',          'shopping_basket',15, 6.5, 0.8, 25,  'market', '{}', 5),
  ('scooter',     'سكوتر',               'two_wheeler',   10, 4.5, 0.6, 18,  'scooter', '{}', 6),
  ('premium',     'مميز',                'workspace_premium', 25, 9.5, 1.5, 45,'inside_city', '{}', 7),
  ('sedan',       'ملاكي',               'directions_car',15, 7.0, 1.0, 30,  'inside_city', '{}', 8)
on conflict (code) do nothing;

insert into market_categories (name, slug, icon, sort_order) values
  ('خضروات', 'vegetables', 'eco', 1),
  ('فواكه',  'fruits',     'nutrition', 2),
  ('لحوم',   'meat',       'set_meal', 3),
  ('دواجن',  'poultry',    'egg', 4),
  ('بقالة',  'groceries',  'shopping_basket', 5)
on conflict (slug) do nothing;

insert into market_products (category_id, name, price, unit, discount, stock)
select c.id, v.name, v.price, v.unit, v.discount, v.stock
from (values
  ('vegetables', 'طماطم بلدي',      12.50, 'كيلو', 0,  120),
  ('vegetables', 'خيار طازج',       14.00, 'كيلو', 10, 90),
  ('vegetables', 'بطاطس',           11.00, 'كيلو', 0,  200),
  ('vegetables', 'بصل أحمر',         9.75, 'كيلو', 0,  150),
  ('fruits',     'موز بلدي',        24.00, 'كيلو', 5,  80),
  ('fruits',     'تفاح أحمر',       38.00, 'كيلو', 0,  60),
  ('fruits',     'برتقال عصير',     16.50, 'كيلو', 0,  110),
  ('meat',       'لحمة بتلو مفرومة',210.00, 'كيلو', 0,  25),
  ('meat',       'لحمة كندوز',      240.00, 'كيلو', 0,  20),
  ('poultry',    'دجاج بلدي',        95.00, 'كيلو', 0,  40),
  ('poultry',    'صدور دجاج',       130.00, 'كيلو', 8,  35),
  ('groceries',  'أرز مصري',         28.00, 'كيلو', 0,  90),
  ('groceries',  'زيت عباد الشمس',   65.00, 'لتر',  0,  70),
  ('groceries',  'سكر',              34.00, 'كيلو', 0,  80),
  ('groceries',  'شاي',              52.00, 'كيس',  0,  45)
) as v(slug, name, price, unit, discount, stock)
join market_categories c on c.slug = v.slug
where not exists (select 1 from market_products p where p.name = v.name);

insert into promo_codes (code, percent_off, min_order) values ('TAWSEL10', 10, 100)
on conflict (code) do nothing;
