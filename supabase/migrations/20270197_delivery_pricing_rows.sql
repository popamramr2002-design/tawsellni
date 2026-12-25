-- ---------------------------------------------------------------------------
-- 20270197_delivery_pricing_rows
-- ---------------------------------------------------------------------------
-- Two rows the طازة cart and the server both read, so the number a customer
-- sees in the cart is the number the receipt carries.
--
--   delivery_pricing        the out-of-region rule: base + per_km × km +
--                           per_minute × minutes, at avg_kmh for the minutes.
--                           Inside a region the region's fixed delivery_fee
--                           still wins; this row is only for a delivery point
--                           no region covers.
--   grocery_max_delivery_km how far طازة will go at all. Beyond it the order is
--                           refused and the message names the distance and the
--                           limit, because a grocery run 30 km away is a
--                           mistake, not a service.
--
-- `delivery_pricing` may already exist on production (created there before this
-- file), so both inserts are idempotent and neither overwrites a value the
-- panel has already changed.
insert into public.app_settings
  (key, value, value_type, category, label_ar, description_ar, min_value, max_value, is_public)
values
  ('delivery_pricing',
   '{"base":10,"per_km":5,"per_minute":0.5,"avg_kmh":22}'::jsonb,
   'json', 'pricing', 'سعر التوصيل خارج المناطق',
   'التوصيل خارج مناطق طازة: سعر أساسي + سعر الكيلومتر + سعر الدقيقة، والسرعة المتوسطة لحساب الدقائق',
   0, null, true),
  ('grocery_max_delivery_km', '15'::jsonb, 'number', 'pricing',
   'أقصى مسافة توصيل', 'أقصى مسافة (كم) يوصلها طازة خارج المناطق — بعدها يُرفض الطلب', 1, 100, true)
on conflict (key) do nothing;
