-- Delivery regions for طازة. The app hides the طازة tab unless the rider's
-- pickup point is inside one active circle, and the cart refuses a delivery
-- point outside the same circle. The dashboard edits this row from
-- «مناطق طازة» (app_settings key = 'market_zones').
--
-- Each zone: centre (lat/lng) + delivery radius in km + its own delivery fee and
-- minimum basket, so a neighbourhood can be priced differently.

insert into public.app_settings (key, value)
values (
  'market_zones',
  '{
    "zones": [
      { "name": "وسط البلد", "lat": 30.0444, "lng": 31.2357, "radius_km": 4.5, "delivery_fee": 15, "min_order": 50, "active": true },
      { "name": "مدينة نصر", "lat": 30.1092, "lng": 31.3138, "radius_km": 5, "delivery_fee": 15, "min_order": 50, "active": true },
      { "name": "مصر الجديدة", "lat": 30.0815, "lng": 31.2876, "radius_km": 3.5, "delivery_fee": 18, "min_order": 50, "active": true },
      { "name": "المهندسين", "lat": 30.0131, "lng": 31.2089, "radius_km": 3.5, "delivery_fee": 18, "min_order": 50, "active": true },
      { "name": "المعادي", "lat": 29.9602, "lng": 31.2569, "radius_km": 4, "delivery_fee": 20, "min_order": 60, "active": true },
      { "name": "فيصل", "lat": 30.0067, "lng": 31.1746, "radius_km": 3.5, "delivery_fee": 20, "min_order": 60, "active": true }
    ]
  }'::jsonb
)
on conflict (key) do nothing;
