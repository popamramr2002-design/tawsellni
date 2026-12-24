-- الملف 01 من 07
-- الشاشة بتتقسم حسب اللي بيسأل: المطبخ يشوف الأكل، والكابتن يشوف البابين والفلوس.
--
-- لو ظهر خطأ، وقف هنا وابعتلي الرسالة — متكملش.
-- الملف ده لوحده كامل، ولو شغّلته تاني مش بيعمل حاجة (idempotent).

-- 20270161_kitchen_order_roles.sql — the order, split by who is asking
--
-- The order screen now has two halves: the kitchen sees what to cook and who is
-- coming for it, the captain sees two doors and the money. Neither half can be
-- assembled on the device, and that is on purpose:
--
--   * `kitchens.phone` is outside every client role's column grant (20270159
--     narrowed the grant to the columns `kitchen_cards` reads), so the captain
--     cannot read the number of the kitchen he is collecting from.
--   * `kitchen_orders` has no policy for a captain at all — only the customer,
--     a member of the kitchen and an admin can select it — so he cannot read the
--     customer's name, the address they wrote or the total he collects.
--   * `requests` and `trips` have no policy for a cook, so she cannot read who
--     accepted her order.
--
-- Widening any of those grants would hand a role a whole table to fix one screen.
-- Two functions, each answering only its own party, are the narrow version:
--
--   kitchen_order_handover(p_order_id)  → a member of that kitchen, or an admin
--   kitchen_delivery_view(p_request_id) → the captain that delivery is assigned
--                                          to, or an admin
--
-- Both are `security definer` with `search_path` pinned, both return
-- `{error: ...}` rather than raising, and both are revoked from `public` and
-- `anon` and granted to `authenticated` only. A refusal is a `{error: ...}`
-- object, not an order with empty fields: the app turns it into «مش قادرين نعرف
-- حالة الكابتن دلوقتي» and never into a state it invented.
--
-- What the cook's function deliberately does NOT return: the customer's name,
-- their address, their number, or their user id. The captain delivers, so the
-- kitchen has no use for any of them, and a function that cannot return them
-- cannot leak them.
--
-- What the captain's function deliberately does NOT return: the dishes, the
-- quantities or the unit prices. He collects a total; he does not read a receipt.
--
-- The money rule, in one place: `total` below is `kitchen_orders.total`, and on a
-- cash order that is what the captain collects — the whole order, with the
-- delivery fee as one of its components rather than an addition. There is no
-- partial payment to describe: `place_kitchen_order` writes a single
-- `payment_method`, so an order is either cash (collect `total`) or wallet
-- (collect nothing). If a split payment is ever introduced, the paid amount has
-- to become a column the app reads, not arithmetic on this screen.

-- ── The cook's half ────────────────────────────────────────────────────────

create or replace function public.kitchen_order_handover(p_order_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_order   public.kitchen_orders%rowtype;
  v_trip    public.trips%rowtype;
  v_captain record;
  v_stage   text;
begin
  select * into v_order from public.kitchen_orders where id = p_order_id;
  if not found then
    return jsonb_build_object('error', 'order_not_found');
  end if;

  if not (public.is_kitchen_member(v_order.kitchen_id) or public.is_admin()) then
    return jsonb_build_object('error', 'unauthorized');
  end if;

  -- The order's own state first: an order the cook rejected, or one that was
  -- already delivered, has no captain to wait for and no auction to watch.
  if v_order.status in ('cancelled', 'rejected') then
    return jsonb_build_object('stage', 'cancelled');
  end if;
  if v_order.status = 'delivered' then
    return jsonb_build_object('stage', 'delivered');
  end if;
  if v_order.request_id is null then
    return jsonb_build_object('stage', 'not_dispatched');
  end if;

  -- A request with no trip is the auction: real, and the honest answer is
  -- «بندور على كابتن», which is not the same sentence as «ما اتبعتش لكابتن».
  select * into v_trip from public.trips where request_id = v_order.request_id;
  if not found then
    return jsonb_build_object('stage', 'searching');
  end if;

  -- The trip's own timestamps, newest first — the same order the captain's
  -- screen reads them in, so the two halves cannot disagree about where the food
  -- is.
  v_stage := case
    when v_trip.completed_at is not null then 'delivered'
    when v_trip.started_at is not null then 'on_the_way'
    when v_trip.arrived_at is not null then 'at_the_kitchen'
    else 'coming'
  end;

  -- The captain's name and number, and the ETA he gave when he bid. `name` is
  -- nullable in `users`; the app prints the sentence without a name rather than
  -- inventing one.
  select u.name, u.phone, o.eta_minutes
    into v_captain
    from public.users u
    left join public.offers o
      on o.request_id = v_order.request_id
     and o.captain_id = u.id
   where u.id = v_trip.captain_id;

  return jsonb_build_object(
    'stage', v_stage,
    'captain_name', v_captain.name,
    'captain_phone', v_captain.phone,
    -- An ETA is only a claim about the future while he is still on his way to
    -- her. Once he is at the door it is a number that was true a minute ago.
    'eta_minutes', case when v_stage = 'coming' then v_captain.eta_minutes else null end,
    'assigned_at', v_trip.accepted_at
  );
end $$;

revoke all on function public.kitchen_order_handover(uuid) from public, anon;
grant execute on function public.kitchen_order_handover(uuid) to authenticated;

-- ── The captain's half ─────────────────────────────────────────────────────

-- The order is found through the delivery it was dispatched into, not the other
-- way round: the captain holds a request id, and `kitchen_orders.request_id` is
-- the only bridge. The index keeps that lookup a range scan rather than a walk
-- over every order the platform has ever taken.
create index if not exists idx_kitchen_orders_request
  on public.kitchen_orders (request_id)
  where request_id is not null;

create or replace function public.kitchen_delivery_view(p_request_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_trip    public.trips%rowtype;
  v_order   public.kitchen_orders%rowtype;
  v_kitchen public.kitchens%rowtype;
  v_pickup  public.kitchen_pickup%rowtype;
  v_stage   text;
  v_pickup_address text;
  v_drop_address   text;
begin
  select * into v_trip from public.trips where request_id = p_request_id;
  if not found then
    -- Not assigned yet, or not his: either way there is nothing to show him.
    return jsonb_build_object('error', 'not_assigned');
  end if;

  if not (v_trip.captain_id = auth.uid() or public.is_admin()) then
    return jsonb_build_object('error', 'unauthorized');
  end if;

  select * into v_order from public.kitchen_orders where request_id = p_request_id;
  if not found then
    return jsonb_build_object('error', 'order_not_found');
  end if;

  select * into v_kitchen from public.kitchens where id = v_order.kitchen_id;
  select * into v_pickup from public.kitchen_pickup where kitchen_id = v_order.kitchen_id;

  -- Street and landmark together: a home kitchen is found by the landmark, and
  -- `requests.pickup_address` (written at dispatch) carries the street alone.
  v_pickup_address := nullif(
    btrim(concat_ws('، ',
      nullif(btrim(coalesce(v_pickup.street_address, '')), ''),
      nullif(btrim(coalesce(v_pickup.landmark, '')), '')
    )),
    ''
  );

  -- What the customer wrote under the address label, then the label itself.
  v_drop_address := nullif(btrim(coalesce(v_order.address->>'details', '')), '');
  if v_drop_address is null then
    v_drop_address := nullif(btrim(coalesce(v_order.address->>'label', '')), '');
  end if;

  v_stage := case
    when v_order.status = 'cancelled' then 'cancelled'
    when v_trip.completed_at is not null then 'delivered'
    when v_trip.started_at is not null then 'to_customer'
    when v_trip.arrived_at is not null then 'at_kitchen'
    else 'to_kitchen'
  end;

  return jsonb_build_object(
    'order_id', v_order.id,
    'request_id', p_request_id,
    'kitchen_name', v_kitchen.name,
    'pickup_address', coalesce(v_pickup_address, ''),
    -- The cook's number, and the only function that hands it to anyone outside
    -- her kitchen: the man standing at her door is the one person who needs it.
    'kitchen_phone', v_kitchen.phone,
    'customer_name', v_order.customer_name,
    -- The number the customer gave at checkout, in the address snapshot. It is
    -- the number the captain rings at the door; it is not the customer's account
    -- phone, which he has no business holding after the delivery.
    'customer_phone', v_order.address->>'phone',
    'drop_address', coalesce(v_drop_address, ''),
    -- What he collects on a cash order. Not `delivery_fee`, which is only his
    -- fare, and not a subtotal: the customer owes the whole order at the door.
    'total', v_order.total,
    'delivery_fee', v_order.delivery_fee,
    'payment_method', v_order.payment_method,
    'stage', v_stage
  );
end $$;

revoke all on function public.kitchen_delivery_view(uuid) from public, anon;
grant execute on function public.kitchen_delivery_view(uuid) to authenticated;
