-- ═══════════════════════════════════════════════════════════════════════════
-- 20270209_captain_cash_gate.sql — the cap becomes real, on every accept
-- ═══════════════════════════════════════════════════════════════════════════
-- `20270208` wrote the rule and nothing called it. A function nobody calls is a
-- policy, not a cap.
--
-- It is a trigger on `trips` rather than a line inside `accept_offer`, for one
-- reason: a captain reaches a delivery through more than one function (the
-- offer accept, the auction, the operator's assignment), and a guard written into
-- one of them is a guard the others walk around. A `before insert` trigger on the
-- trip is the single place every path passes through.
--
-- What it refuses, and only that: a trip whose request carries a kitchen order
-- with cash still due, taken by a captain the gate says no to. Rides and parcels
-- are untouched — `captain_can_take_cash_order` is about kitchen cash, and this
-- trigger returns immediately when there is no kitchen order on the request.
--
-- The refusal is a raised exception, because the accept functions raise on
-- refusal and the app already turns those into sentences. The hint carries the
-- numbers so the screen can say why rather than «حصل خطأ».
--
-- Verification: parsed with libpg_query and terminated. No database is touched.
-- ═══════════════════════════════════════════════════════════════════════════

create or replace function public.enforce_captain_cash_gate()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_due    numeric(10, 2);
  v_gate   jsonb;
begin
  if new.captain_id is null or new.request_id is null then
    return new;
  end if;

  -- The order's own frozen number. Never recomputed here: a projection that
  -- changes between accept and collection is a guard that leaks.
  select o.due_amount into v_due
    from public.kitchen_orders o
   where o.request_id = new.request_id
     and o.cash_collected_at is null
   limit 1;

  if v_due is null or v_due <= 0 then
    return new;
  end if;

  v_gate := public.captain_can_take_cash_order(new.captain_id, v_due);

  if coalesce((v_gate ->> 'ok')::boolean, false) is not true then
    raise exception 'CASH_GATE_REFUSED'
      using detail = v_gate::text,
            hint = case v_gate ->> 'reason'
                     when 'settle_first' then
                       'لازم تسلّم الكاش اللي معاك قبل ما تاخد طلب كاش جديد.'
                     when 'past_daily_deadline' then
                       'وقت التسليم اليومي عدّى — سلّم الكاش الأول.'
                     when 'over_cap' then
                       'الكاش اللي معاك واللي هتاخده هيعدّي الحد المسموح.'
                     else
                       'مش قادرين نأكد إنك تقدر تاخد طلب كاش دلوقتي.'
                   end;
  end if;

  return new;
end $$;

drop trigger if exists trg_captain_cash_gate on public.trips;
create trigger trg_captain_cash_gate
  before insert on public.trips
  for each row
  execute function public.enforce_captain_cash_gate();

-- ── The case that must stay true ───────────────────────────────────────────
-- Not a runnable test in this repository (there is no database here), but the
-- assertion the database owner should run, kept beside the guard so it cannot be
-- forgotten when the numbers move:
--
--   cap 2000, settle-now 1000, captain holding 1900:
--     select public.captain_can_take_cash_order(captain, 150);
--     -> {"ok": false, "reason": "settle_first", "cash_in_hand": 1900, ...}
--   and the accept of an order whose due is 150 raises CASH_GATE_REFUSED,
--   because 1900 is already above the settle-now line of 1000.
--
-- The arithmetic behind it: he may not accept while holding half the cap or more,
-- and he may never project past the cap. Both are rows; neither is in this file.
