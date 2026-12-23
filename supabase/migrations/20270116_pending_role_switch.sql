-- ═══════════════════════════════════════════════════════════════════════════
-- 20270116_pending_role_switch.sql — a role under review is not a working role
-- ═══════════════════════════════════════════════════════════════════════════
-- Found in the 2026-12-23 review: `switch_active_role` accepted a role with
-- status 'pending', and three shipment functions gate on `users.role`, so an
-- account with no approved documents could switch into a pending captain role
-- and then accept, pick up and deliver shipments and collect cash on delivery.
--
-- Part 1 refuses an unapproved role at the switch. 'rider' is exempt on
-- purpose: three rider rows are pending and refusing them would lock ordinary
-- users out of their own account, and rider needs no documents.
--
-- Part 2 is the three shipment functions, written out in full rather than
-- patched, so this file contains the result and not the intention. Their only
-- change is the captain check: `users.role = 'captain'` became
-- `public.my_captain_verified()`, matching the ride side.
-- ═══════════════════════════════════════════════════════════════════════════

-- ── 1. The switch refuses a role that is not approved ──────────────────────
CREATE OR REPLACE FUNCTION public.switch_active_role(p_role user_role)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_status text;
  v_blocked_until timestamptz;
begin
  select status, blocked_until into v_status, v_blocked_until
    from public.user_roles
   where user_id = auth.uid() and role = p_role;

  if v_status is null then
    raise exception 'role_not_held';
  end if;

  -- Auto-lift an expired temporary ban.
  if v_status = 'suspended' and v_blocked_until is not null and v_blocked_until <= now() then
    update public.user_roles
       set status = 'approved', blocked_until = null, block_reason = null, updated_at = now()
     where user_id = auth.uid() and role = p_role;
    v_status := 'approved';
  end if;

  if v_status = 'suspended' then
    raise exception 'role_suspended';
  end if;

  -- A role that needs documents must be approved before it can be worn.
  -- 'rider' is exempt: it needs no documents, and pending riders must still
  -- be able to use their own account.
  if v_status <> 'approved' and p_role <> 'rider' then
    raise exception 'role_not_approved' using errcode = '42501',
      hint = 'your request is still under review';
  end if;

  if v_status not in ('approved', 'pending') then
    raise exception 'role_not_approved';
  end if;

  -- deactivate all
  update public.user_roles set active = false where user_id = auth.uid();
  -- activate selected
  update public.user_roles set active = true where user_id = auth.uid() and role = p_role;
  -- update users.role (active role)
  update public.users set role = p_role, role_selected = true where id = auth.uid();
end $function$;


-- ── 2. The shipment functions ask the verified question ──────────────────

CREATE OR REPLACE FUNCTION public.captain_accept_shipment(p_shipment_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_captain_id uuid := auth.uid();
  v_is_captain boolean;
  v_shipment public.shipments%rowtype;
  v_balance numeric(12,2);
  v_grace int;
  v_deadline timestamptz;
  v_cod numeric(10,2);
  v_floor numeric(12,2);
begin
  if v_captain_id is null then
    return jsonb_build_object('error', 'unauthenticated');
  end if;

  v_is_captain := public.my_captain_verified();
  if not coalesce(v_is_captain, false) then
    return jsonb_build_object('error', 'not_a_captain');
  end if;

  -- The row lock is what makes two captains tapping «قبول» at the same time
  -- resolvable: the second caller gets `shipment_not_available`, never a
  -- double assignment.
  select * into v_shipment
  from public.shipments
  where id = p_shipment_id
    and status = 'pending'
    and carrier_id is null
  for update skip locked;

  if not found then
    return jsonb_build_object(
      'error', 'shipment_not_available',
      'message', 'الشحنة غير متاحة أو تم إسنادها بالفعل'
    );
  end if;

  -- A captain without a wallet row gets one so the balance lookup is total.
  insert into public.wallets (user_id, balance)
  values (v_captain_id, 0)
  on conflict (user_id) do nothing;

  select balance into v_balance
  from public.wallets where user_id = v_captain_id
  for update;

  select coalesce((value #>> '{}')::int, 30) into v_grace
  from public.app_settings where key = 'shipment_payment_grace_minutes';
  v_grace := coalesce(v_grace, 30);

  select coalesce((value #>> '{}')::numeric, -200) into v_floor
  from public.app_settings where key = 'captain_min_wallet_balance';
  v_floor := coalesce(v_floor, -200);

  if v_balance <= v_floor then
    return jsonb_build_object(
      'error', 'wallet_below_limit',
      'balance', v_balance,
      'floor', v_floor,
      'topup_required', round(greatest(0, -v_balance), 2)
    );
  end if;

  -- COD: the recipient pays the captain, so no wallet movement at acceptance.
  if v_shipment.payment_status = 'cod_to_carrier' or v_shipment.payment_channel = 'cod' then
    v_cod := coalesce(v_shipment.cod_amount, v_shipment.price);
    update public.shipments set
      carrier_id = v_captain_id,
      status = 'assigned',
      assigned_at = now(),
      payment_status = 'cod_to_carrier',
      payment_channel = 'cod',
      cod_amount = v_cod,
      cancel_reason = null,
      payment_deadline = null
    where id = v_shipment.id;

    return jsonb_build_object(
      'success', true,
      'shipment_id', v_shipment.id,
      'payment_status', 'cod_to_carrier',
      'wallet_balance', v_balance,
      'amount_due', 0,
      'cod_amount', v_cod,
      'grace_until', null
    );
  end if;

  -- Prepaid: the sender has already settled the freight with the platform, so
  -- accepting the parcel moves no money. Before this branch the prepaid channel
  -- fell through to the wallet branch below and charged the captain for a parcel
  -- that was already paid (and turned a zero balance into a grace window).
  if v_shipment.payment_channel = 'prepaid' then
    update public.shipments set
      carrier_id = v_captain_id,
      status = 'assigned',
      assigned_at = now(),
      payment_status = 'paid_to_platform',
      payment_channel = 'prepaid',
      cod_amount = null,
      cancel_reason = null,
      payment_deadline = null
    where id = v_shipment.id;

    return jsonb_build_object(
      'success', true,
      'shipment_id', v_shipment.id,
      'payment_status', 'paid_to_platform',
      'wallet_balance', v_balance,
      'amount_due', 0,
      'cod_amount', null,
      'grace_until', null
    );
  end if;

  if v_balance >= v_shipment.price then
    update public.wallets
    set balance = balance - v_shipment.price, updated_at = now()
    where user_id = v_captain_id;

    insert into public.transactions (user_id, type, amount, status, ref, note)
    values (
      v_captain_id,
      'adjustment',
      -v_shipment.price,
      'completed',
      v_shipment.id::text,
      'دفع قيمة شحنة #' || left(v_shipment.id::text, 8)
    );

    update public.shipments set
      carrier_id = v_captain_id,
      status = 'assigned',
      assigned_at = now(),
      payment_status = 'paid_to_platform',
      payment_channel = 'wallet',
      cancel_reason = null,
      payment_deadline = null
    where id = v_shipment.id;

    return jsonb_build_object(
      'success', true,
      'shipment_id', v_shipment.id,
      'payment_status', 'paid_to_platform',
      'wallet_balance', v_balance - v_shipment.price,
      'amount_due', 0,
      'cod_amount', null,
      'grace_until', null
    );
  end if;

  -- Not enough balance: assign anyway and give the captain a grace window,
  -- measured from now, that a cron returns to the auction when it lapses.
  v_deadline := now() + make_interval(mins => v_grace);

  update public.shipments set
    carrier_id = v_captain_id,
    status = 'assigned',
    assigned_at = now(),
    payment_status = 'pending',
    payment_channel = 'wallet',
    cancel_reason = null,
    payment_deadline = v_deadline
  where id = v_shipment.id;

  return jsonb_build_object(
    'success', true,
    'shipment_id', v_shipment.id,
    'payment_status', 'pending',
    'wallet_balance', v_balance,
    'amount_due', v_shipment.price - v_balance,
    'cod_amount', null,
    'grace_until', v_deadline
  );
end $function$;



CREATE OR REPLACE FUNCTION public.captain_pickup_shipment(p_shipment_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_captain_id uuid := auth.uid();
  v_is_captain boolean;
  v_shipment public.shipments%rowtype;
begin
  if v_captain_id is null then
    return jsonb_build_object('error', 'unauthenticated');
  end if;

  v_is_captain := public.my_captain_verified();
  if not coalesce(v_is_captain, false) then
    return jsonb_build_object('error', 'not_a_captain');
  end if;

  select * into v_shipment
  from public.shipments
  where id = p_shipment_id
    and carrier_id = v_captain_id
  for update;

  if not found then
    return jsonb_build_object('error', 'not_yours');
  end if;

  if v_shipment.status in ('delivered', 'cancelled') then
    return jsonb_build_object('error', 'shipment_closed');
  end if;

  if v_shipment.status = 'picked_up' then
    return jsonb_build_object(
      'success', true,
      'shipment_id', v_shipment.id,
      'status', 'picked_up'
    );
  end if;

  if v_shipment.status not in ('assigned', 'pending') then
    return jsonb_build_object('error', 'invalid_status');
  end if;

  update public.shipments
  set status = 'picked_up'
  where id = v_shipment.id;

  insert into public.shipment_checkpoints (shipment_id, name, status, timestamp)
  values (v_shipment.id, 'تم استلام الشحنة', 'picked_up', now());

  return jsonb_build_object(
    'success', true,
    'shipment_id', v_shipment.id,
    'status', 'picked_up'
  );
end $function$;



CREATE OR REPLACE FUNCTION public.captain_deliver_shipment(p_shipment_id uuid, p_proof_photo_url text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_captain_id uuid := auth.uid();
  v_is_captain boolean;
  v_shipment public.shipments%rowtype;
begin
  if v_captain_id is null then
    return jsonb_build_object('error', 'unauthenticated');
  end if;

  v_is_captain := public.my_captain_verified();
  if not coalesce(v_is_captain, false) then
    return jsonb_build_object('error', 'not_a_captain');
  end if;

  select * into v_shipment
  from public.shipments
  where id = p_shipment_id
    and carrier_id = v_captain_id
  for update;

  if not found then
    return jsonb_build_object('error', 'not_yours');
  end if;

  if v_shipment.status in ('delivered', 'cancelled') then
    return jsonb_build_object('error', 'shipment_closed');
  end if;

  if v_shipment.payment_status = 'cod_to_carrier' then
    return jsonb_build_object('error', 'use_cod_collect');
  end if;

  if v_shipment.payment_status <> 'paid_to_platform' then
    return jsonb_build_object('error', 'not_paid');
  end if;

  update public.shipments set
    status = 'delivered',
    proof_photo_url = coalesce(p_proof_photo_url, proof_photo_url)
  where id = v_shipment.id;

  insert into public.shipment_checkpoints (shipment_id, name, status, timestamp)
  values (v_shipment.id, 'تم التسليم', 'delivered', now());

  return jsonb_build_object(
    'success', true,
    'shipment_id', v_shipment.id,
    'status', 'delivered'
  );
end $function$;
