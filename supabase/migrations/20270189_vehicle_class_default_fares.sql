-- Default fares for the city classes the panel has not priced.
--
-- Five of the six `inside_city` rows had no base, per-km or minimum, so every
-- class fell back to the zone's number and a فان quoted what a موتوسيكل quotes.
-- The admin authorised these starting numbers; every one of them is editable
-- from the price sheet afterwards, and the table — not this file — is the source
-- of truth from the first edit.
--
-- Safety: a row is touched only when ALL THREE fare columns are empty. A number
-- the admin sets later is never overwritten, so re-running this is a no-op and
-- cannot undo a panel change. The van already carries 18 / 9 / 25 and is left
-- exactly as it is.
update public.service_vehicle_types v
   set base_fare = d.base_fare,
       per_km    = d.per_km,
       min_fare  = d.min_fare,
       updated_at = now()
  from (values
          ('scooter',     7.00::numeric,  4.00::numeric, 15.00::numeric),
          ('tricycle',    8.00::numeric,  4.50::numeric, 18.00::numeric),
          ('private',    12.00::numeric,  6.50::numeric, 25.00::numeric),
          ('quarter_ton',20.00::numeric,  9.00::numeric, 40.00::numeric),
          ('half_ton',   30.00::numeric, 12.00::numeric, 60.00::numeric)
       ) as d(vehicle_type_key, base_fare, per_km, min_fare)
 where v.vehicle_type_key = d.vehicle_type_key
   and v.service_type_id = (select id from public.service_types where code = 'inside_city')
   and v.base_fare is null
   and v.per_km is null
   and v.min_fare is null;
