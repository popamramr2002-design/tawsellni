-- 20270349_shipment_refusal_source.sql
-- One table, two answers: the captain's put-away and the courier's refusal.
--
-- The courier's reject used to be a session-only hide that wrote nothing, so a
-- parcel refused all day looked untouched to the owner. It now writes the same
-- `shipment_dismissals` row through the same function, tagged `refused`.
--
-- The tag is what keeps his own rule true: «وعند عمل تحديث لقائمة الطلبات يظهر
-- الطلب مرة أخرى». A `refused` row is a record for the owner and is left out of
-- the hide, so the parcel still comes back to that courier on his next refresh.
-- A `put_away` row behaves exactly as it did before this migration.

ALTER TABLE public.shipment_dismissals
  ADD COLUMN IF NOT EXISTS source text NOT NULL DEFAULT 'put_away';

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conname = 'shipment_dismissals_source_check'
  ) THEN
    ALTER TABLE public.shipment_dismissals
      ADD CONSTRAINT shipment_dismissals_source_check
      CHECK (source IN ('put_away', 'refused'));
  END IF;
END
$$;

-- The old one-argument signature is replaced: the default keeps every existing
-- caller (the captain's screen) on `put_away` without changing a line of it.
DROP FUNCTION IF EXISTS public.dismiss_shipment(uuid);

CREATE OR REPLACE FUNCTION public.dismiss_shipment(
  p_shipment_id uuid,
  p_source text DEFAULT 'put_away'
)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_updated timestamptz;
  v_source text;
begin
  if auth.uid() is null then
    raise exception 'NOT_SIGNED_IN';
  end if;

  v_source := coalesce(nullif(p_source, ''), 'put_away');
  if v_source not in ('put_away', 'refused') then
    raise exception 'BAD_DISMISSAL_SOURCE';
  end if;

  select s.updated_at into v_updated
    from public.shipments s
   where s.id = p_shipment_id;

  if v_updated is null then
    raise exception 'SHIPMENT_NOT_FOUND';
  end if;

  insert into public.shipment_dismissals (shipment_id, captain_id, shipment_updated_at, source)
  values (p_shipment_id, auth.uid(), v_updated, v_source)
  on conflict (shipment_id, captain_id) do update
     set shipment_updated_at = excluded.shipment_updated_at,
         source = excluded.source,
         created_at = now();
end;
$function$
;

GRANT EXECUTE ON FUNCTION public.dismiss_shipment(uuid, text) TO anon, authenticated, service_role, postgres;

-- The undo he is offered in the same second takes the record back. RLS already
-- lets a captain delete his own rows; this only makes the delete one call.
CREATE OR REPLACE FUNCTION public.undismiss_shipment(p_shipment_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null then
    raise exception 'NOT_SIGNED_IN';
  end if;

  delete from public.shipment_dismissals
   where shipment_id = p_shipment_id
     and captain_id = auth.uid();
end;
$function$
;

GRANT EXECUTE ON FUNCTION public.undismiss_shipment(uuid) TO anon, authenticated, service_role, postgres;
