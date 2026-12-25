-- 20270296_shipment_dismissals.sql
-- A captain can put a shipment away, and it stays away until the shipment moves.
--
-- Applied to production on 2026-12-25 before this file existed, which is why the
-- replay could not rebuild it. Reconstructed from the live database on
-- 2026-12-25: the table, its constraints, indexes, policies and grants, and the
-- function that writes the dismissal.

CREATE TABLE IF NOT EXISTS public.shipment_dismissals (
  shipment_id uuid NOT NULL,
  captain_id uuid NOT NULL,
  shipment_updated_at timestamp with time zone NOT NULL,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  CONSTRAINT shipment_dismissals_pkey PRIMARY KEY (shipment_id, captain_id),
  CONSTRAINT shipment_dismissals_shipment_id_fkey FOREIGN KEY (shipment_id) REFERENCES public.shipments(id) ON DELETE CASCADE,
  CONSTRAINT shipment_dismissals_captain_id_fkey FOREIGN KEY (captain_id) REFERENCES auth.users(id) ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS shipment_dismissals_captain_idx
  ON public.shipment_dismissals USING btree (captain_id, shipment_id);

ALTER TABLE public.shipment_dismissals ENABLE ROW LEVEL SECURITY;

CREATE POLICY "shipment dismissals: own rows read" ON public.shipment_dismissals
  AS PERMISSIVE FOR SELECT USING (((captain_id = auth.uid()) OR is_admin()));
CREATE POLICY "shipment dismissals: own rows write" ON public.shipment_dismissals
  AS PERMISSIVE FOR INSERT WITH CHECK ((captain_id = auth.uid()));
CREATE POLICY "shipment dismissals: own rows delete" ON public.shipment_dismissals
  AS PERMISSIVE FOR DELETE USING ((captain_id = auth.uid()));

CREATE OR REPLACE FUNCTION public.dismiss_shipment(p_shipment_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_updated timestamptz;
begin
  if auth.uid() is null then
    raise exception 'NOT_SIGNED_IN';
  end if;

  select s.updated_at into v_updated
    from public.shipments s
   where s.id = p_shipment_id;

  if v_updated is null then
    raise exception 'SHIPMENT_NOT_FOUND';
  end if;

  insert into public.shipment_dismissals (shipment_id, captain_id, shipment_updated_at)
  values (p_shipment_id, auth.uid(), v_updated)
  on conflict (shipment_id, captain_id) do update
     set shipment_updated_at = excluded.shipment_updated_at,
         created_at = now();
end;
$function$
;

-- The platform's default grants for a new table, reproduced explicitly so the
-- replay grants what production grants. RLS, not the grant, is what restricts
-- an anonymous caller: every policy keys on auth.uid().
GRANT ALL ON TABLE public.shipment_dismissals TO anon, authenticated, service_role, postgres;
