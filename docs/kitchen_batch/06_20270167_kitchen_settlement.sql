-- الملف 06 من 07
-- المطبخ بيتقبض أول ما الكابتن يستلم الأكل: المبلغ كامل، مرة واحدة، من غير عمولة.
--
-- لو ظهر خطأ، وقف هنا وابعتلي الرسالة — متكملش.
-- الملف ده لوحده كامل، ولو شغّلته تاني مش بيعمل حاجة (idempotent).

-- 20270167_kitchen_settlement.sql — she is paid when the food leaves her hands
--
-- The hole this closes, found while chasing a commission line on her wallet:
-- **nothing paid the cook.** `place_kitchen_order` debits the customer and writes
-- the order; the captain is paid through the trip lifecycle; and there was no
-- step anywhere in the schema that credited a kitchen. Her wallet door opened
-- onto a wallet that could never receive anything.
--
-- The model the owner confirmed, in his words: «فلوسها بتدخل محفظتها أول ما
-- المندوب يستلم الأكل من عندها، مش بعد ما يوصل للعميل». So the moment is
-- `on_the_way` — the transition `20270165`'s trigger already produces when the
-- captain starts, which is the moment he has the food.
--
-- The amount is `kitchen_orders.subtotal`, in full. **No commission is deducted**:
-- the platform's revenue is the service fee the customer pays at checkout, and
-- `kitchen_orders.commission_pct` / `commission_amount` stay in place, unread,
-- because dropping columns from a table with real rows to tidy a model is a worse
-- trade than a comment. Nothing in this file reads either of them.
--
-- What happens when the delivery then fails: she keeps the money. She cooked the
-- food and handed it over, and the platform absorbs the loss — the same risk
-- model that keeps captains from fronting money. There is deliberately **no
-- clawback here**: money never leaves her wallet once it lands. A failed delivery
-- is recovered from the captain's wallet, not from hers.
--
-- Idempotency is the requirement that matters most, because a double credit is
-- real money out of the owner's pocket and invisible until it is expensive. The
-- `transactions` row is the guard: a partial unique index on the settlement `ref`
-- makes a second insert for the same order impossible, and the wallet is credited
-- **only when that insert actually returned a row**. A trigger firing twice, a
-- replay, or a re-run of this file credits her once.
--
-- Verification: syntax check only. No database is touched by this repository; the
-- file is applied by the database owner, after `20270165` (which produces the
-- `on_the_way` transition this listens for).

-- ── 1. One settlement per order, enforced by the database ───────────────────
-- A partial index rather than a constraint on `ref`: `ref` carries other kinds of
-- reference across the app, and only settlement refs are unique per order.
create unique index if not exists uniq_kitchen_settlement_ref
  on public.transactions (ref)
  where ref like 'kitchen_settlement:%';

-- ── 2. The settlement itself ────────────────────────────────────────────────
create or replace function public.kitchen_settle_on_collection()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_owner    uuid;
  v_amount   numeric;
  v_ref      text;
  v_inserted uuid;
begin
  -- Only the move into `on_the_way`, and only once per row state change.
  if new.status <> 'on_the_way' then
    return new;
  end if;
  if old.status is not distinct from new.status then
    return new;
  end if;

  v_amount := coalesce(new.subtotal, 0);
  if v_amount <= 0 then
    -- A zero subtotal is not a payment. Writing a 0.00 line into her history
    -- would be noise she has to read past.
    return new;
  end if;

  -- Who is paid: the kitchen's owner, then any member, oldest first. A kitchen
  -- with nobody linked is not an error — it is a kitchen the operator has not
  -- attached an account to yet — and this function must not invent a payee.
  select user_id into v_owner
    from public.kitchen_members
   where kitchen_id = new.kitchen_id
   order by (role = 'owner') desc, created_at
   limit 1;

  if v_owner is null then
    return new;
  end if;

  v_ref := 'kitchen_settlement:' || new.id::text;

  -- The guard. If this returns no row, the order has already been settled and
  -- nothing below runs: no second wallet credit, no second history line.
  insert into public.transactions (user_id, type, amount, status, ref, note)
  values (
    v_owner,
    'adjustment',
    v_amount,
    'completed',
    v_ref,
    -- Words she can read in her own history, naming the order she cooked.
    'مستحقات أكل بيتي — طلب #' || left(new.id::text, 6)
  )
  on conflict do nothing
  returning id into v_inserted;

  if v_inserted is null then
    return new;
  end if;

  -- A wallet row may not exist yet for a cook who has never been paid. Creating
  -- it here is the difference between "her first order pays her" and "her first
  -- order is silently dropped because there was nowhere to put the money".
  insert into public.wallets (user_id) values (v_owner)
  on conflict (user_id) do nothing;

  update public.wallets
     set balance = balance + v_amount,
         updated_at = now()
   where user_id = v_owner;

  return new;
end $$;

revoke all on function public.kitchen_settle_on_collection() from public, anon, authenticated;

drop trigger if exists trg_kitchen_settle_on_collection on public.kitchen_orders;
create trigger trg_kitchen_settle_on_collection
  after update of status
  on public.kitchen_orders
  for each row
  execute function public.kitchen_settle_on_collection();
