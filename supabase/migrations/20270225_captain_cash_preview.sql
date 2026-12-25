-- ═══════════════════════════════════════════════════════════════════════════
-- 20270213_captain_cash_preview.sql — he sees the cash before he taps accept
-- ═══════════════════════════════════════════════════════════════════════════
-- `20270209` makes the cap real: a trip insert for a kitchen order with cash due
-- is refused with `CASH_GATE_REFUSED` when the captain cannot take it. That is
-- the right place for the rule and the wrong place to first learn about it: the
-- captain finds out by being refused, on a button he already pressed.
--
-- This is the read that lets the screen say it first. Same gate function, same
-- numbers, no second copy of the arithmetic: it asks
-- `captain_can_take_cash_order(auth.uid(), due)` and returns its answer with the
-- amount attached.
--
-- Who may ask: the caller must already be in this request's conversation — he
-- has made an offer on it, or he is its captain — or be the operator. Without
-- that check this function is a way to read any stranger's order total, and a
-- read that answers for everyone is a leak with a friendly name.
--
-- The refusal itself stays the trigger's job. This returns `ok: false` and the
-- reason; the trigger still raises if the app ignores it, because a screen is not
-- a guard.
--
-- Verification: parsed with libpg_query and terminated. No database is touched.
-- ═══════════════════════════════════════════════════════════════════════════

create or replace function public.captain_cash_preview(p_request_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_uid uuid := auth.uid();
  v_due numeric(10, 2);
  v_gate jsonb;
begin
  if v_uid is null then
    return jsonb_build_object('error', 'unauthorized');
  end if;

  if not public.is_admin()
     and not exists (
       select 1 from public.offers o
        where o.request_id = p_request_id and o.captain_id = v_uid
     )
     and not exists (
       select 1 from public.trips t
        where t.request_id = p_request_id and t.captain_id = v_uid
     )
  then
    return jsonb_build_object('error', 'unauthorized');
  end if;

  -- The order's own frozen number, exactly as the trigger reads it.
  select o.due_amount into v_due
    from public.kitchen_orders o
   where o.request_id = p_request_id
     and o.cash_collected_at is null
   limit 1;

  if v_due is null or v_due <= 0 then
    return jsonb_build_object(
      'due_amount', 0, 'ok', true, 'reason', 'no_cash',
      'cap', public.captain_cash_in_hand_cap(),
      'settle_now_at', round(public.captain_cash_in_hand_cap() * 0.5, 2)
    );
  end if;

  v_gate := public.captain_can_take_cash_order(v_uid, v_due);

  -- The cap and the settle line travel on every answer, not only on a refusal:
  -- the screen prints «الإجمالي 550 من 2000» before he presses, and a number that
  -- appears only after a refusal is a number he cannot plan with.
  return coalesce(v_gate, '{}'::jsonb) || jsonb_build_object(
    'due_amount', v_due,
    'cap', public.captain_cash_in_hand_cap(),
    'settle_now_at', round(public.captain_cash_in_hand_cap() * 0.5, 2)
  );
end $$;

revoke all on function public.captain_cash_preview(uuid) from public, anon;
grant execute on function public.captain_cash_preview(uuid) to authenticated;

comment on function public.captain_cash_preview(uuid) is
  'What a captain would be carrying if he took this request, and whether the cash gate would let him (20270213). Read-only; the trigger in 20270209 is still the refusal.';
