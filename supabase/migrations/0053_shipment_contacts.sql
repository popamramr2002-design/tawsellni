-- 0053_shipment_contacts.sql
--
-- Why this exists
-- ---------------
-- The shipping form now collects the sender's and recipient's names and
-- phones and a detailed delivery address (building, floor, apartment, notes)
-- so the captain can actually hand the parcel over. Until now those values
-- lived only in the local draft and were dropped on submit, so the captain's
-- delivery screen had no way to show them.
--
-- `default ''` keeps every existing row valid and makes the columns safe to
-- read from older deployments (the Flutter repository treats an empty string
-- as "not provided"). All statements are idempotent.

alter table public.shipments
  add column if not exists sender_name text not null default '';

alter table public.shipments
  add column if not exists sender_phone text not null default '';

alter table public.shipments
  add column if not exists recipient_name text not null default '';

alter table public.shipments
  add column if not exists recipient_phone text not null default '';

alter table public.shipments
  add column if not exists building text not null default '';

alter table public.shipments
  add column if not exists apartment text not null default '';

alter table public.shipments
  add column if not exists floor text not null default '';

alter table public.shipments
  add column if not exists delivery_notes text not null default '';

comment on column public.shipments.sender_name is
  'اسم المرسل — shown to the captain on the delivery screen.';
comment on column public.shipments.sender_phone is
  'جوال المرسل — the captain can call it.';
comment on column public.shipments.recipient_name is
  'اسم المستلم — the person the parcel is handed to.';
comment on column public.shipments.recipient_phone is
  'جوال المستلم — the captain calls it on arrival.';
comment on column public.shipments.building is
  'رقم المبنى/العمارة في عنوان التسليم.';
comment on column public.shipments.floor is
  'الدور في عنوان التسليم.';
comment on column public.shipments.apartment is
  'رقم الشقة في عنوان التسليم.';
comment on column public.shipments.delivery_notes is
  'ملاحظات المندوب الخاصة بالتسليم.';
