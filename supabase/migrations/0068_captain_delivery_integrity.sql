-- 0068_captain_delivery_integrity.sql
-- Hardens the proof-of-delivery path:
--   * captain_deliver_shipment and captain_collect_cod now require the parcel
--     to have been picked up first (no skipping the picked-up state).
--   * both RPCs become idempotent: a repeat call on an already-delivered
--     shipment returns success instead of an error, so a flaky network cannot
--     turn a successful delivery into a failure.
--   * storage UPDATE policy so the captain can upsert a proof photo.

-- ---------- 1. wallet delivery (idempotent + pickup enforced) ----------
create or replace function public.captain_deliver_shipment(
  p_shipment_id uuid,
  p_proof_photo_url text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_captain_id uuid := auth.uid();
  v_is_captain boolean;
  v_shipment public.shipments%rowtype;
begin
  if v_captain_id is null then
    return jsonb_build_object('error', 'unauthenticated');
  end if;

  select coalesce(u.role = 'captain', false) into v_is_captain
  from public.users u where u.id = v_captain_id;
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

  -- Idempotent retry: an already-delivered wallet shipment is a success.
  if v_shipment.status = 'delivered' then
    return jsonb_build_object(
      'success', true,
      'shipment_id', v_shipment.id,
      'status', 'delivered',
      'idempotent', true
    );
  end if;

  if v_shipment.status in ('cancelled') then
    return jsonb_build_object('error', 'shipment_closed');
  end if;

  -- Pickup must happen before delivery; blocks skipping the picked-up state.
  if v_shipment.status not in ('picked_up', 'in_transit', 'at_hub', 'out_for_delivery') then
    return jsonb_build_object('error', 'not_picked_up');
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

  if not exists (
    select 1 from public.shipment_checkpoints
    where shipment_id = v_shipment.id and status = 'delivered'
  ) then
    insert into public.shipment_checkpoints (shipment_id, name, status, timestamp)
    values (v_shipment.id, 'تم التسليم', 'delivered', now());
  end if;

  return jsonb_build_object(
    'success', true,
    'shipment_id', v_shipment.id,
    'status', 'delivered'
  );
end $$;

comment on function public.captain_deliver_shipment(uuid, text) is
  'يسمح للكابتن المُسند تسليم شحنة مدفوعة (wallet) وتسجيل إثبات التسليم. يتطلب استلامًا مسبقًا ويكون idempotent.';

-- ---------- 2. COD collection (idempotent + pickup enforced) ----------
create or replace function public.captain_collect_cod(p_shipment_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_captain_id uuid := auth.uid();
  v_shipment public.shipments%rowtype;
  v_fee_percent numeric(5,2);
  v_fee numeric(10,2);
  v_balance numeric(12,2);
  v_cod numeric(10,2);
begin
  if v_captain_id is null then
    return jsonb_build_object('error', 'unauthenticated');
  end if;

  select * into v_shipment
  from public.shipments
  where id = p_shipment_id
    and carrier_id = v_captain_id
  for update;

  if not found then
    return jsonb_build_object('error', 'not_cod_or_not_yours');
  end if;

  -- Idempotent retry: an already-collected COD shipment is a success.
  if v_shipment.status = 'delivered' and v_shipment.payment_status = 'cod_collected' then
    return jsonb_build_object(
      'success', true,
      'shipment_id', v_shipment.id,
      'payment_status', 'cod_collected',
      'cod_amount', v_shipment.cod_amount,
      'platform_fee', v_shipment.platform_fee,
      'idempotent', true
    );
  end if;

  if v_shipment.payment_status <> 'cod_to_carrier' then
    return jsonb_build_object('error', 'not_cod_or_not_yours');
  end if;

  if v_shipment.status in ('delivered', 'cancelled') then
    return jsonb_build_object('error', 'shipment_closed');
  end if;

  -- Pickup must happen before delivery.
  if v_shipment.status not in ('picked_up', 'in_transit', 'at_hub', 'out_for_delivery') then
    return jsonb_build_object('error', 'not_picked_up');
  end if;

  select coalesce((value #>> '{}')::numeric, 15) into v_fee_percent
  from public.app_settings where key = 'shipment_platform_fee_percent';
  v_fee_percent := coalesce(v_fee_percent, 15);

  v_cod := coalesce(v_shipment.cod_amount, v_shipment.price);
  v_fee := round(v_cod * v_fee_percent / 100, 2);

  insert into public.wallets (user_id, balance)
  values (v_captain_id, 0)
  on conflict (user_id) do nothing;

  update public.wallets
  set balance = balance - v_fee, updated_at = now()
  where user_id = v_captain_id
  returning balance into v_balance;

  insert into public.transactions (user_id, type, amount, status, ref, note)
  values (
    v_captain_id,
    'commission',
    -v_fee,
    'completed',
    v_shipment.id::text,
    'عمولة منصة على شحنة COD #' || left(v_shipment.id::text, 8)
  );

  update public.shipments set
    status = 'delivered',
    payment_status = 'cod_collected',
    platform_fee = v_fee,
    cod_amount = v_cod,
    cod_collected_at = now()
  where id = v_shipment.id;

  if not exists (
    select 1 from public.shipment_checkpoints
    where shipment_id = v_shipment.id and status = 'delivered'
  ) then
    insert into public.shipment_checkpoints (shipment_id, name, status, timestamp)
    values (v_shipment.id, 'تم التسليم', 'delivered', now());
  end if;

  return jsonb_build_object(
    'success', true,
    'shipment_id', v_shipment.id,
    'payment_status', 'cod_collected',
    'cod_amount', v_cod,
    'platform_fee', v_fee,
    'wallet_balance', v_balance
  );
end $$;

comment on function public.captain_collect_cod(uuid) is
  'يسجّل تسليم شحنة COD وتحصيل الكابتن للمبلغ نقدًا، ويخصم عمولة المنصة من محفظته. يتطلب استلامًا مسبقًا ويكون idempotent.';

-- ---------- 3. storage UPDATE policy for upsert ----------
drop policy if exists "captain updates own shipment proof" on storage.objects;
create policy "captain updates own shipment proof" on storage.objects for update to authenticated
using (
  bucket_id = 'shipment-proofs'
  and (storage.foldername(name))[1] = auth.uid()::text
)
with check (
  bucket_id = 'shipment-proofs'
  and (storage.foldername(name))[1] = auth.uid()::text
);

-- ---------- 4. grants ----------
revoke all on function public.captain_deliver_shipment(uuid, text) from public;
revoke all on function public.captain_deliver_shipment(uuid, text) from anon;
grant execute on function public.captain_deliver_shipment(uuid, text) to authenticated;

revoke all on function public.captain_collect_cod(uuid) from public;
revoke all on function public.captain_collect_cod(uuid) from anon;
grant execute on function public.captain_collect_cod(uuid) to authenticated;