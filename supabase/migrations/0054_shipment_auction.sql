-- 0054_shipment_auction.sql
--
-- Why this exists
-- ---------------
-- Until now a shipment had no captain-facing life of its own: operations set
-- `carrier_id` and the app only ever read one shipment by id. Freight is meant
-- to be a small auction — every `pending` parcel with no carrier is visible to
-- every captain, the first one to accept locks it, and the captain settles the
-- freight value with the platform (wallet) or collects it from the recipient
-- (COD) before the parcel is handed over.
--
-- Deviations from the K2.1 draft, forced by the schema that is already live:
--
--   * `payment_method` already exists (0033, `not null default 'cash'`) and
--     holds the rider's chosen method code, which the app displays. It is NOT
--     overloaded with 'wallet'/'cod'; the settlement channel lives in the new
--     `payment_channel` column instead, so no existing row is rewritten.
--   * `cancellation_reason` is not added: 0033 already has `cancel_reason`, and
--     a second column would be a silent duplicate.
--   * `transactions.type` is the `tx_type` enum
--     ('topup','withdraw','trip_earning','commission','refund','adjustment').
--     The draft used a non-existent 'shipment_payment' value; this file uses
--     `adjustment` for the captain's freight debit and `commission` for the
--     platform's COD cut, with `ref` = shipment id.
--   * `notifications` has (user_id, title, body, payload, read_at) — no `type`
--     column — so the notification kind goes into `payload`.
--   * `shipments.status` had a check constraint from 0033 without 'assigned';
--     it is dropped and recreated with the new value before anything writes it.
--
-- Every statement is idempotent: re-running the file on a migrated project is a
-- no-op (constraints are dropped-if-exists, columns are add-if-not-exists, the
-- settings rows use `on conflict do nothing`, functions are `create or replace`).

-- ---------- 1. columns ----------
alter table public.shipments
  add column if not exists assigned_at timestamptz,
  add column if not exists payment_status text not null default 'pending',
  add column if not exists payment_deadline timestamptz,
  add column if not exists payment_channel text,
  add column if not exists cod_amount numeric(10,2),
  add column if not exists platform_fee numeric(10,2),
  add column if not exists cod_collected_at timestamptz;

-- `drop ... if exists` + `add` keeps the constraint definition in one place on
-- a re-run instead of stacking duplicates.
alter table public.shipments
  drop constraint if exists shipments_payment_status_check;
alter table public.shipments
  add constraint shipments_payment_status_check
  check (payment_status in (
    'pending', 'paid_to_platform', 'cod_to_carrier', 'cod_collected', 'refunded'
  ));

alter table public.shipments
  drop constraint if exists shipments_payment_channel_check;
alter table public.shipments
  add constraint shipments_payment_channel_check
  check (payment_channel is null or payment_channel in ('wallet', 'cod', 'prepaid'));

-- 0033 only allowed the six checkpoint states; the auction needs `assigned`.
alter table public.shipments
  drop constraint if exists shipments_status_check;
alter table public.shipments
  add constraint shipments_status_check
  check (status in (
    'pending', 'assigned', 'picked_up', 'in_transit', 'at_hub',
    'out_for_delivery', 'delivered', 'cancelled'
  ));

comment on column public.shipments.assigned_at is
  'لحظة قبول الكابتن للشحنة من المزاد.';
comment on column public.shipments.payment_status is
  'حالة تسوية قيمة الشحنة: pending | paid_to_platform | cod_to_carrier | cod_collected | refunded.';
comment on column public.shipments.payment_deadline is
  'آخر لحظة يدفع فيها الكابتن قبل أن تعود الشحنة للمزاد (فقط عندما لا يكفي الرصيد).';
comment on column public.shipments.payment_channel is
  'قناة التسوية: wallet (الكابتن يدفع للمنصة) أو cod (المستلم يدفع للكابتن).';
comment on column public.shipments.cod_amount is
  'المبلغ الذي يستلمه الكابتن نقدًا عند التسليم (COD).';
comment on column public.shipments.platform_fee is
  'عمولة المنصة المخصومة من محفظة الكابتن عند تحصيل COD.';

-- ---------- 2. the auction index ----------
-- Partial: only the rows a captain can actually accept, newest first.
create index if not exists idx_shipments_available
  on public.shipments (created_at desc)
  where carrier_id is null and status = 'pending';

-- ---------- 3. settings ----------
insert into public.app_settings (key, value) values
  ('shipment_payment_grace_minutes', '30'::jsonb),
  ('shipment_auto_assign_deadline_minutes', '5'::jsonb),
  ('shipment_platform_fee_percent', '15'::jsonb)
on conflict (key) do nothing;

-- ---------- 4. RLS ----------
-- One policy for every audience. A captain sees:
--   (a) their own shipments as a rider,
--   (b) shipments assigned to them,
--   (c) every parcel still open in the auction.
alter table public.shipments enable row level security;

drop policy if exists "shipments rider read" on public.shipments;
drop policy if exists "shipments captain read available" on public.shipments;
drop policy if exists "shipments captain read" on public.shipments;
create policy "shipments captain read" on public.shipments
  for select to authenticated
  using (
    rider_id = auth.uid()
    or carrier_id = auth.uid()
    or (
      status = 'pending'
      and carrier_id is null
      and exists (
        select 1 from public.users u
        where u.id = auth.uid() and u.role = 'captain'
      )
    )
    or is_admin()
  );

-- `shipments_v` (0042) runs with security_invoker, so it inherits the policy
-- above without any change.

-- ---------- 5. accept (atomic) ----------
create or replace function public.captain_accept_shipment(p_shipment_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_captain_id uuid := auth.uid();
  v_is_captain boolean;
  v_shipment public.shipments%rowtype;
  v_balance numeric(12,2);
  v_grace int;
  v_deadline timestamptz;
  v_cod numeric(10,2);
begin
  if v_captain_id is null then
    return jsonb_build_object('error', 'unauthenticated');
  end if;

  select coalesce(u.role = 'captain', false) into v_is_captain
  from public.users u where u.id = v_captain_id;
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
end $$;

comment on function public.captain_accept_shipment(uuid) is
  'يقبل الكابتن شحنة متاحة (pending + بلا ناقل) ويخصم قيمتها من المحفظة، أو يمنحه مهلة إن كان الرصيد ناقصًا. COD لا يُخصم من المحفظة.';

-- ---------- 6. late wallet payment ----------
create or replace function public.captain_pay_shipment(p_shipment_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_captain_id uuid := auth.uid();
  v_shipment public.shipments%rowtype;
  v_balance numeric(12,2);
begin
  if v_captain_id is null then
    return jsonb_build_object('error', 'unauthenticated');
  end if;

  select * into v_shipment
  from public.shipments
  where id = p_shipment_id
    and carrier_id = v_captain_id
    and payment_status = 'pending'
  for update;

  if not found then
    return jsonb_build_object('error', 'not_found_or_paid');
  end if;

  insert into public.wallets (user_id, balance)
  values (v_captain_id, 0)
  on conflict (user_id) do nothing;

  select balance into v_balance
  from public.wallets where user_id = v_captain_id
  for update;

  if v_balance < v_shipment.price then
    return jsonb_build_object(
      'error', 'insufficient_balance',
      'balance', v_balance,
      'required', v_shipment.price
    );
  end if;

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
    payment_status = 'paid_to_platform',
    payment_channel = 'wallet',
    payment_deadline = null
  where id = v_shipment.id;

  return jsonb_build_object(
    'success', true,
    'shipment_id', v_shipment.id,
    'payment_status', 'paid_to_platform',
    'wallet_balance', v_balance - v_shipment.price
  );
end $$;

comment on function public.captain_pay_shipment(uuid) is
  'يدفع الكابتن قيمة شحنة أُسندت إليه وما زالت payment_status = pending، بعد إعادة محاولة الرصيد.';

-- ---------- 7. COD collection ----------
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
    and payment_status = 'cod_to_carrier'
  for update;

  if not found then
    return jsonb_build_object('error', 'not_cod_or_not_yours');
  end if;

  if v_shipment.status in ('delivered', 'cancelled') then
    return jsonb_build_object('error', 'shipment_closed');
  end if;

  select coalesce((value #>> '{}')::numeric, 15) into v_fee_percent
  from public.app_settings where key = 'shipment_platform_fee_percent';
  v_fee_percent := coalesce(v_fee_percent, 15);

  v_cod := coalesce(v_shipment.cod_amount, v_shipment.price);
  v_fee := round(v_cod * v_fee_percent / 100, 2);

  insert into public.wallets (user_id, balance)
  values (v_captain_id, 0)
  on conflict (user_id) do nothing;

  -- The captain is holding the recipient's cash, so the platform commission is
  -- debited from the wallet immediately. A negative balance is a debt the next
  -- top-up clears; it never blocks handing the parcel over.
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

  insert into public.shipment_checkpoints (shipment_id, name, status, timestamp)
  values (v_shipment.id, 'تم التسليم', 'delivered', now());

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
  'يسجّل تسليم شحنة COD وتحصيل الكابتن للمبلغ نقدًا، ويخصم عمولة المنصة من محفظته.';

-- ---------- 8. grace expiry ----------
create or replace function public.check_shipment_payment_deadlines()
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row record;
  v_count integer := 0;
begin
  for v_row in
    select id, carrier_id
    from public.shipments
    where payment_status = 'pending'
      and payment_deadline is not null
      and payment_deadline < now()
    for update skip locked
  loop
    update public.shipments set
      carrier_id = null,
      status = 'pending',
      assigned_at = null,
      payment_status = 'pending',
      payment_channel = null,
      payment_deadline = null,
      cancel_reason = 'payment_timeout'
    where id = v_row.id;

    if v_row.carrier_id is not null then
      insert into public.notifications (user_id, title, body, payload)
      values (
        v_row.carrier_id,
        'انتهت مهلة الدفع',
        'تم إلغاء إسناد الشحنة #' || left(v_row.id::text, 8) || ' بسبب عدم الدفع',
        jsonb_build_object(
          'kind', 'shipment_payment_timeout',
          'shipment_id', v_row.id
        )
      );
    end if;

    v_count := v_count + 1;
  end loop;

  return v_count;
end $$;

comment on function public.check_shipment_payment_deadlines() is
  'يعيد الشحنات التي انتهت مهلة دفعها إلى المزاد وينبّه الكابتن السابق. يُشغَّل من pg_cron كل دقيقتين.';

-- ---------- 9. grants ----------
-- Only signed-in users; the cron function is service-role only so a client can
-- never cancel somebody else's assignment by calling it.
revoke all on function public.captain_accept_shipment(uuid) from public;
revoke all on function public.captain_pay_shipment(uuid) from public;
revoke all on function public.captain_collect_cod(uuid) from public;
revoke all on function public.check_shipment_payment_deadlines() from public;

-- Supabase's default privileges grant EXECUTE to anon explicitly, so
-- `revoke ... from public` alone is not enough: anon keeps the grant it was
-- given at creation time. Revoke it by name.
revoke all on function public.captain_accept_shipment(uuid) from anon;
revoke all on function public.captain_pay_shipment(uuid) from anon;
revoke all on function public.captain_collect_cod(uuid) from anon;
revoke all on function public.check_shipment_payment_deadlines() from anon;
revoke all on function public.check_shipment_payment_deadlines() from authenticated;

grant execute on function public.captain_accept_shipment(uuid) to authenticated;
grant execute on function public.captain_pay_shipment(uuid) to authenticated;
grant execute on function public.captain_collect_cod(uuid) to authenticated;

-- ---------- 10. schedule ----------
do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule(
      'check-shipment-deadlines',
      '*/2 * * * *',
      'select public.check_shipment_payment_deadlines();'
    );
  end if;
end $$;
