-- Reference catalogue: 9 services in the order shown in the app's home grid.
-- Adds the pickup ("بيك اب") service and aligns labels/ordering with the product screens.

update service_types set name = 'الشحن والنقل', sort_order = 3 where code = 'freight';
update service_types set name = 'طازة',        sort_order = 4 where code = 'market';
update service_types set name = 'ملاكي',       sort_order = 5 where code = 'sedan';
update service_types set name = 'سكوتر',       sort_order = 6 where code = 'scooter';
update service_types set name = 'مميز',        sort_order = 8 where code = 'premium';
update service_types set name = 'الطرود',      sort_order = 9 where code = 'parcel';

insert into service_types (code, name, icon, base_fare, per_km, per_min, min_fare, scope, variants, sort_order)
values ('pickup', 'بيك اب', 'pickup', 22, 8.0, 1.1, 40, 'pickup', array['ربع نقل','نص نقل'], 7)
on conflict (code) do update
  set name = excluded.name,
      icon = excluded.icon,
      base_fare = excluded.base_fare,
      per_km = excluded.per_km,
      per_min = excluded.per_min,
      min_fare = excluded.min_fare,
      scope = excluded.scope,
      variants = excluded.variants,
      sort_order = excluded.sort_order;
