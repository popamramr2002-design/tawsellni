-- 20270292_kitchen_request_summary.sql
-- The captain's card needs the order's contents and its money in one place.
--
-- Applied to production on 2026-12-25 before this file existed, which is why
-- the replay could not rebuild it. Reconstructed from pg_get_functiondef and
-- information_schema on 2026-12-25, not from memory.

ALTER TABLE public.requests ADD COLUMN IF NOT EXISTS due_amount numeric;
ALTER TABLE public.requests ADD COLUMN IF NOT EXISTS items_count integer;
ALTER TABLE public.requests ADD COLUMN IF NOT EXISTS items_summary text;
ALTER TABLE public.requests ADD COLUMN IF NOT EXISTS order_total numeric;
ALTER TABLE public.requests ADD COLUMN IF NOT EXISTS paid_amount numeric;

CREATE OR REPLACE FUNCTION public.kitchen_request_summary()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_count integer := 0;
  v_names text;
begin
  -- Nothing to do unless this order is now attached to a request, and the
  -- summary is written once: a re-dispatch must not overwrite what an earlier
  -- dispatch already froze onto the row the captain may already be looking at.
  if new.request_id is null then
    return new;
  end if;

  select
    coalesce(sum(coalesce((item->>'qty')::int, 1)), 0),
    string_agg(coalesce(item->>'name', item->>'dish_name', '—'), ' و ' order by ord)
      filter (where ord <= 2)
  into v_count, v_names
  from jsonb_array_elements(coalesce(new.items, '[]'::jsonb)) with ordinality as t(item, ord);

  -- The food is written once; the money is rewritten every time it moves. A
  -- deposit taken after dispatch would otherwise leave the captain looking at a
  -- stale "paid" figure, and that is the one number on his card he acts on.
  update public.requests
     set items_count = coalesce(items_count, v_count),
         items_summary = coalesce(items_summary, v_names),
         order_total = new.total,
         paid_amount = new.paid_amount,
         due_amount = new.due_amount
   where id = new.request_id
     and variant = 'kitchen';

  return new;
end $function$
;

CREATE TRIGGER trg_kitchen_request_summary
  AFTER INSERT OR UPDATE OF request_id, paid_amount, due_amount ON public.kitchen_orders
  FOR EACH ROW WHEN ((new.request_id IS NOT NULL))
  EXECUTE FUNCTION kitchen_request_summary();
