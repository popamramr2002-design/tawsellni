-- ═══════════════════════════════════════════════════════════════════════════
-- 20270251_kitchens_service_is_food.sql — «أكل» is not a ride
-- ═══════════════════════════════════════════════════════════════════════════
-- The `services` row for kitchens was written with the defaults of the table it
-- was added to: `category = 'mobility'`, `provider_type = 'captain'`,
-- `pricing_model = 'distance'`. So the panel filed «أكل» under «نقل», priced it
-- «لكل رحلة (حسب المسافة)», and showed «0 مركبة» beside it. Four symptoms, one
-- row, and every one of them reads as a broken service to anyone scanning the
-- panel.
--
-- What a kitchen actually is: a food service, provided by a store, priced per
-- order rather than per kilometre. The money is not set here — `service_fees` and
-- the kitchen's own columns carry every number, and the owner edits them from the
-- panel — this only stops the row describing a vehicle.
--
-- `requires_tracking` is left exactly as it is: the delivery leg is tracked by a
-- captain, and this file has no business changing what dispatch does.
--
-- Verification: parsed with libpg_query and terminated. One row, matched by code
-- so a different id on another database still gets it.
-- ═══════════════════════════════════════════════════════════════════════════

update public.services
   set category = 'food',
       provider_type = 'store',
       pricing_model = 'fixed',
       updated_at = now()
 where code = 'kitchens';

-- The panel groups by category and only knows the labels it is given, so the
-- category is added to the panel's own list in the same change; an unknown value
-- would print as the raw word «food» beside the service.
