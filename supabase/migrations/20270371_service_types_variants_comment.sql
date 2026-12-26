-- The column stays, and the reason goes where the next person will read it.
--
-- `service_vehicle_types` rows are the truth about which classes a scope offers.
-- `service_types.variants` is the fallback `_variantsFor` reads when a device has
-- no class rows at all: a first launch with no connection. It is read on purpose,
-- so it is not the "value that exists and nothing reads" defect, and it must not
-- be dropped until that fallback is removed from the app.
--
-- Idempotent: a comment is replaced, not duplicated.

comment on column public.service_types.variants is
  'Class-name fallback for a device with no service_vehicle_types rows (first launch offline). The class rows are the truth; this is read only when they are absent. Do not drop while _variantsFor still falls back to it.';
