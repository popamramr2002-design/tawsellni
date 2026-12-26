-- «موتوسكيل» in طازة's class list is missing a letter.
--
-- The class lists in `service_types.variants` are the fallback the app shows on
-- a device that has no `service_vehicle_types` rows yet. Every lookup that turns
-- a class name into the key a captain is matched against reads the correct
-- spelling «موتوسيكل», and the admin's normaliser only trims and folds hamza and
-- ta-marbuta, so the misspelt string could never resolve to a class: it was a
-- card that matched nothing.
--
-- طازة already has its scooter class row, so nothing on a phone changes today.
-- This fixes the fallback list so the one day it is used it shows a class that
-- exists.
--
-- Idempotent: the second run matches no row.

update public.service_types
   set variants = array_replace(variants, 'موتوسكيل', 'موتوسيكل')
 where 'موتوسكيل' = any (variants);
