-- 0064_shipment_declared_value.sql
--
-- Why this exists
-- ---------------
-- The booking form only stored the delivery fee (`price`). Competitor apps
-- (inDrive, etc.) ask the sender to declare the value of the goods so the
-- parcel can be insured and so the captain knows what they are carrying.
-- `price` stays the delivery fee; `declared_value` is the goods value, used
-- for insurance tiers and COD reconciliation. It is optional (default 0).

alter table public.shipments
  add column if not exists declared_value numeric(10,2) not null default 0;

comment on column public.shipments.declared_value is
  'قيمة الشحنة (قيمة البضاعة) المعلنة من المرسل، منفصلة عن رسوم التوصيل؛ تُستخدم للتأمين.';

-- Insurance coverage scales with the declared value: free up to the base
-- coverage, then the insurance add-on covers the rest up to its cap.
-- (No schema change needed; the app reads declared_value.)