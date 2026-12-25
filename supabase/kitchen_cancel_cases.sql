-- The five ways a kitchen order ends, and the exact money each one moves.
--
-- Run it against any database that has the migrations applied:
--
--   psql "$DATABASE_URL" -f supabase/kitchen_cancel_cases.sql
--
-- It writes nothing: every case is a call to `kitchen_cancel_split`, which is a
-- pure function of (status, paid). A wrong split raises, so a silent pass is
-- impossible — the script ends with «all five cases hold».
do $$
declare
  v_customer numeric;
  v_cook     numeric;
begin
  -- 1. The platform could not find a captain. Our failure: the deposit goes
  --    back whole and the cook is paid nothing, because nothing was cooked.
  select customer, cook into v_customer, v_cook
    from public.kitchen_cancel_split('dispatch_stalled', 20);
  if v_customer <> 20 or v_cook <> 0 then
    raise exception 'dispatch_stalled: expected 20/0, got %/%', v_customer, v_cook;
  end if;

  -- 2. Nobody accepted at all.
  select customer, cook into v_customer, v_cook
    from public.kitchen_cancel_split('pending', 20);
  if v_customer <> 20 or v_cook <> 0 then
    raise exception 'pending: expected 20/0, got %/%', v_customer, v_cook;
  end if;

  -- 3. The cook accepted, then the customer cancelled. Half back, half to her,
  --    and the customer's half takes the rounding so the two always sum.
  select customer, cook into v_customer, v_cook
    from public.kitchen_cancel_split('preparing', 20);
  if v_customer <> 10 or v_cook <> 10 then
    raise exception 'preparing: expected 10/10, got %/%', v_customer, v_cook;
  end if;

  select customer, cook into v_customer, v_cook
    from public.kitchen_cancel_split('preparing', 25);
  if v_customer <> 12.50 or v_cook <> 12.50 then
    raise exception 'preparing 25: expected 12.50/12.50, got %/%', v_customer, v_cook;
  end if;

  select customer, cook into v_customer, v_cook
    from public.kitchen_cancel_split('preparing', 21);
  if v_customer + v_cook <> 21 then
    raise exception 'preparing 21: the halves do not sum to the deposit: %/%', v_customer, v_cook;
  end if;

  -- 4. A captain was being looked for but the cook had accepted: a customer
  --    cancellation still splits, because she has cooked.
  select customer, cook into v_customer, v_cook
    from public.kitchen_cancel_split('dispatching', 20);
  if v_customer <> 10 or v_cook <> 10 then
    raise exception 'dispatching: expected 10/10, got %/%', v_customer, v_cook;
  end if;

  -- 5. Already on the way to the customer.
  select customer, cook into v_customer, v_cook
    from public.kitchen_cancel_split('on_the_way', 20);
  if v_customer <> 10 or v_cook <> 10 then
    raise exception 'on_the_way: expected 10/10, got %/%', v_customer, v_cook;
  end if;

  -- A cash order paid nothing: nothing to split, nothing refunded.
  select customer, cook into v_customer, v_cook
    from public.kitchen_cancel_split('preparing', 0);
  if v_customer <> 0 or v_cook <> 0 then
    raise exception 'nothing paid: expected 0/0, got %/%', v_customer, v_cook;
  end if;

  raise notice 'all five cases hold, plus the two that must move nothing';
end $$;
