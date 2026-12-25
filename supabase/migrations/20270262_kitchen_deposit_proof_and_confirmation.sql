-- 20270262_kitchen_deposit_proof_and_confirmation.sql
--
-- The customer can upload a transfer screenshot and nothing can confirm it, so
-- the button is a dead end. His decision, unchanged since 12:12: «يرفع التحويل
-- وياكد الادمن» — the customer uploads, the admin confirms.
--
--   claimed -> (customer uploads the proof) -> still claimed
--   claimed -> (admin approves)             -> paid
--   claimed -> (admin rejects with a note)  -> still claimed, with the note
--
-- A deposit that is already `paid` cannot be re-claimed by uploading again, and
-- only the order's own customer may upload: the function checks `user_id`
-- against `auth.uid()` rather than trusting the id it was handed.
--
-- The admin side uses `public.is_admin()`, the same check every other admin RPC
-- uses, so it inherits the two-factor window it already enforces.

begin;

alter table public.kitchen_orders
  add column if not exists deposit_proof_url text,
  add column if not exists deposit_proof_note text;

comment on column public.kitchen_orders.deposit_proof_url is
  'The transfer screenshot the customer uploaded for the deposit. Set only while deposit_status = claimed.';
comment on column public.kitchen_orders.deposit_proof_note is
  'Why the admin rejected the proof. Empty on approval.';

create or replace function public.submit_kitchen_deposit_proof(
  p_order_id uuid,
  p_proof_url text
) returns jsonb
language plpgsql security definer set search_path = public
as $function$
declare
  v_user  uuid := auth.uid();
  v_order public.kitchen_orders%rowtype;
begin
  if v_user is null then
    return jsonb_build_object('error', 'unauthorized');
  end if;

  if p_proof_url is null or length(btrim(p_proof_url)) < 8 then
    return jsonb_build_object('error', 'missing_proof');
  end if;

  select * into v_order
    from public.kitchen_orders
   where id = p_order_id
     for update;

  if not found then
    return jsonb_build_object('error', 'not_found');
  end if;

  -- The order's own customer and nobody else. This is the hole worth naming:
  -- without it any signed-in account could attach a screenshot to any order.
  if v_order.user_id <> v_user then
    return jsonb_build_object('error', 'not_yours');
  end if;

  -- Only a deposit that is waiting for confirmation can take a proof. A paid
  -- one cannot be un-paid by uploading again.
  if v_order.deposit_status <> 'claimed' then
    return jsonb_build_object(
      'error', 'not_claimable',
      'deposit_status', v_order.deposit_status
    );
  end if;

  update public.kitchen_orders
     set deposit_proof_url = p_proof_url,
         deposit_proof_note = null,
         updated_at = now()
   where id = p_order_id;

  return jsonb_build_object('ok', true, 'deposit_status', 'claimed');
end $function$;

comment on function public.submit_kitchen_deposit_proof(uuid, text) is
  'The order''s customer attaches the transfer screenshot for a claimed deposit. Writes only while deposit_status = claimed.';

create or replace function public.confirm_kitchen_deposit(
  p_order_id uuid,
  p_approved boolean,
  p_note text default null
) returns jsonb
language plpgsql security definer set search_path = public
as $function$
declare
  v_order public.kitchen_orders%rowtype;
begin
  if not public.is_admin() then
    return jsonb_build_object('error', 'forbidden');
  end if;

  select * into v_order
    from public.kitchen_orders
   where id = p_order_id
     for update;

  if not found then
    return jsonb_build_object('error', 'not_found');
  end if;

  if v_order.deposit_status <> 'claimed' then
    return jsonb_build_object(
      'error', 'not_claimed',
      'deposit_status', v_order.deposit_status
    );
  end if;

  if p_approved then
    update public.kitchen_orders
       set deposit_status = 'paid',
           deposit_proof_note = null,
           updated_at = now()
     where id = p_order_id;
    return jsonb_build_object('ok', true, 'deposit_status', 'paid');
  end if;

  update public.kitchen_orders
     set deposit_proof_note = coalesce(nullif(btrim(p_note), ''), 'rejected'),
         updated_at = now()
   where id = p_order_id;

  return jsonb_build_object(
    'ok', true,
    'deposit_status', 'claimed',
    'note', coalesce(nullif(btrim(p_note), ''), 'rejected')
  );
end $function$;

comment on function public.confirm_kitchen_deposit(uuid, boolean, text) is
  'Admin confirms or rejects a claimed deposit. Approve moves claimed to paid; reject keeps claimed and records the note.';

revoke all on function public.submit_kitchen_deposit_proof(uuid, text) from public, anon;
revoke all on function public.confirm_kitchen_deposit(uuid, boolean, text) from public, anon;
grant execute on function public.submit_kitchen_deposit_proof(uuid, text) to authenticated;
grant execute on function public.confirm_kitchen_deposit(uuid, boolean, text) to authenticated;

commit;
