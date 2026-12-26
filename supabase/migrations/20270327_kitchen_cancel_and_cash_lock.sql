-- Item 86: «اللي بيلغي بعد ما المطبخ يطبخ يتقفل عليه الكاش تلقائي.»
--
-- Two halves, and the first one was missing entirely: a customer had no way to
-- cancel a kitchen order at all. `set_kitchen_order_status` authorises the
-- kitchen and the admin only, so every cancel in the system was somebody
-- else's decision. This adds the customer's own cancel, and the consequence the
-- list asks for: cancelling after the kitchen has started cooking locks cash on
-- that person, automatically, and leaves a trace saying why and on which order.
--
-- The lock is the same `users.cash_allowed` switch the admin has (item 85), so
-- there is one idea of «cash is off for this person», not two. Turning it back
-- on is the admin's switch; this only ever turns it off.

alter table public.users
  add column if not exists cash_allowed boolean not null default true;

-- ---------- the trace ----------
create table if not exists public.cash_locks (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users(id) on delete cascade,
  reason text not null,
  order_id uuid references public.kitchen_orders(id) on delete set null,
  locked_at timestamptz not null default now(),
  released_at timestamptz,
  released_by uuid references public.users(id) on delete set null
);

create index if not exists cash_locks_user_idx
  on public.cash_locks (user_id, locked_at desc);

comment on table public.cash_locks is
  'Every automatic cash lock, and the order that caused it (item 86). Releasing is the admin switch on users.cash_allowed.';

alter table public.cash_locks enable row level security;

drop policy if exists "own cash locks" on public.cash_locks;
create policy "own cash locks" on public.cash_locks for select to authenticated
  using (user_id = auth.uid() or is_admin());

revoke all on public.cash_locks from anon, authenticated;
grant select on public.cash_locks to authenticated;

-- ---------- the customer's cancel ----------
create or replace function public.cancel_my_kitchen_order(
  p_order_id uuid,
  p_reason text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_order public.kitchen_orders%rowtype;
  v_cooked boolean;
begin
  select * into v_order from public.kitchen_orders where id = p_order_id;
  if not found then
    return jsonb_build_object('error', 'order_not_found');
  end if;

  -- Only the customer on the order. The kitchen keeps its own path, and the
  -- admin keeps `admin_stop_kitchen_order`.
  if auth.uid() is null or v_order.user_id <> auth.uid() then
    return jsonb_build_object('error', 'unauthorized');
  end if;

  if v_order.status in ('delivered', 'cancelled', 'rejected') then
    return jsonb_build_object('error', 'already_closed', 'status', v_order.status);
  end if;

  -- Once the captain is riding, the thing that happened is a refusal at the
  -- door, and that has its own rule and its own money outcome. Two exits for one
  -- event would make whichever the customer taps first the rule, so the cancel
  -- stops here and the app points at the delivery instead.
  if v_order.status = 'on_the_way' then
    return jsonb_build_object('error', 'cancel_too_late_delivery');
  end if;

  -- «بعد ما المطبخ يطبخ»: the moment the kitchen says it started preparing.
  v_cooked := v_order.status in ('preparing', 'dispatching', 'dispatch_stalled');

  update public.kitchen_orders
     set status = 'cancelled', updated_at = now()
   where id = p_order_id;

  if v_cooked then
    update public.users
       set cash_allowed = false
     where id = v_order.user_id
       and cash_allowed;

    insert into public.cash_locks (user_id, reason, order_id)
    values (
      v_order.user_id,
      coalesce(nullif(btrim(coalesce(p_reason, '')), ''), 'cancelled_after_cooking'),
      p_order_id
    );
  end if;

  return jsonb_build_object(
    'order_id', p_order_id,
    'status', 'cancelled',
    'cash_locked', v_cooked
  );
end $$;

comment on function public.cancel_my_kitchen_order(uuid, text) is
  'The customer cancels their own kitchen order. Cancelling after the kitchen started cooking locks cash on them and records it in cash_locks (item 86).';

revoke all on function public.cancel_my_kitchen_order(uuid, text) from public, anon;
grant execute on function public.cancel_my_kitchen_order(uuid, text) to authenticated;
