-- 0063_shipment_stops.sql
--
-- Adds multi-destination (multi-drop) support to freight shipments: the
-- intermediate stops between pickup and final dropoff are stored as a jsonb
-- array of {lat, lng, address}, mirroring requests.stops_json (0001).

alter table public.shipments
  add column if not exists stops_json jsonb not null default '[]'::jsonb;

comment on column public.shipments.stops_json is
  'Intermediate drop-off points between pickup and final destination (multi-drop).';