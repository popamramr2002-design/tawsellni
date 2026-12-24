-- الملف 02 من 07
-- طلب السحب من المحفظة، واعتماده أو رفضه من الإدارة.
--
-- لو ظهر خطأ، وقف هنا وابعتلي الرسالة — متكملش.
-- الملف ده لوحده كامل، ولو شغّلته تاني مش بيعمل حاجة (idempotent).

-- 20270163_request_withdrawal.sql
-- One door for a withdrawal, and it is the server's.
--
-- The table's RLS let a signed-in user insert their own `pending` row directly,
-- which meant the two rules that make a withdrawal sane were never applied: the
-- minimum and the daily maximum. `min_withdrawal` and `max_withdrawal_daily`
-- have been settings since 20270103 and nothing read them on the request path;
-- `approve_withdrawal` only checks the balance, and only at approval, by which
-- point an operator is looking at a request that should never have existed.
--
-- This function is now the only way a request is created: the insert policy and
-- the insert grant both go, so a client that tries the table directly is refused
-- by the database rather than trusted. Every refusal names the rule it broke,
-- because a withdrawal that fails without saying why is a support ticket.
--
-- security definer on purpose: the caller has no insert right any more, and the
-- function must read `app_settings` and `wallets` for a user whose row-level
-- policies would otherwise hide them. search_path is pinned so the definer body
-- cannot be redirected at a table an attacker controls.

create or replace function public.request_withdrawal(
  p_provider text,
  p_amount numeric,
  p_account text
)
returns uuid
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $$
declare
  v_user      uuid := auth.uid();
  v_balance   numeric;
  v_min       numeric;
  v_max_daily numeric;
  v_taken     numeric;
  v_id        uuid;
begin
  if v_user is null then
    raise exception 'WITHDRAWAL_NOT_SIGNED_IN'
      using hint = 'سجّل الدخول الأول، وبعدين اطلب السحب.';
  end if;

  if p_provider is null
     or p_provider not in ('vodafone_cash', 'etisalat_cash', 'instapay') then
    raise exception 'WITHDRAWAL_PROVIDER_UNKNOWN'
      using hint = 'اختار فودافون كاش أو اتصالات كاش أو إنستاباي.';
  end if;

  if p_account is null or length(btrim(p_account)) < 6 then
    raise exception 'WITHDRAWAL_ACCOUNT_MISSING'
      using hint = 'اكتب رقم المحفظة أو عنوان إنستاباي اللي هنحوّل عليه.';
  end if;

  if p_amount is null or p_amount <= 0 then
    raise exception 'WITHDRAWAL_AMOUNT_NOT_POSITIVE'
      using hint = 'المبلغ لازم يكون أكبر من صفر.';
  end if;

  -- The two settings, with the values 20270103 seeded as the floor of the
  -- fallback: a settings row that has been deleted must not remove the rule.
  select coalesce((value #>> '{}')::numeric, 200)
    into v_min
    from app_settings where key = 'min_withdrawal';
  v_min := coalesce(v_min, 200);

  select coalesce((value #>> '{}')::numeric, 5000)
    into v_max_daily
    from app_settings where key = 'max_withdrawal_daily';
  v_max_daily := coalesce(v_max_daily, 5000);

  if p_amount < v_min then
    raise exception 'WITHDRAWAL_BELOW_MINIMUM'
      using hint = format('أقل مبلغ للسحب %s ج.م.', to_char(v_min, 'FM999999990.00'));
  end if;

  -- Today, in the database's own day, and counting everything that is not
  -- rejected: a request an operator has not reviewed yet is still money spoken
  -- for, and counting only approved ones would let a user queue five requests
  -- that each pass the cap on their own.
  select coalesce(sum(amount), 0)
    into v_taken
    from withdrawal_requests
   where user_id = v_user
     and status <> 'rejected'
     and created_at >= date_trunc('day', now());

  if v_taken + p_amount > v_max_daily then
    raise exception 'WITHDRAWAL_DAILY_LIMIT'
      using hint = format('حد السحب اليومي %s ج.م، وطلبت %s النهارده.',
                          to_char(v_max_daily, 'FM999999990.00'),
                          to_char(v_taken, 'FM999999990.00'));
  end if;

  select balance into v_balance from wallets where user_id = v_user;
  if coalesce(v_balance, 0) < p_amount then
    raise exception 'WITHDRAWAL_INSUFFICIENT_BALANCE'
      using hint = format('رصيدك %s ج.م، والطلب %s ج.م.',
                          to_char(coalesce(v_balance, 0), 'FM999999990.00'),
                          to_char(p_amount, 'FM999999990.00'));
  end if;

  insert into withdrawal_requests (user_id, provider, amount, account_number, status)
  values (v_user, p_provider, p_amount, btrim(p_account), 'pending')
  returning id into v_id;

  return v_id;
end $$;

-- The door is the function now. A direct insert is refused by the database, not
-- merely discouraged by the app.
drop policy if exists "users create own withdrawal" on public.withdrawal_requests;
revoke insert on public.withdrawal_requests from authenticated, anon;

-- Re-running this file must not fail and must not widen anything back.
do $$
begin
  if exists (
    select 1 from pg_policies
     where schemaname = 'public'
       and tablename = 'withdrawal_requests'
       and policyname = 'users create own withdrawal'
  ) then
    execute 'drop policy "users create own withdrawal" on public.withdrawal_requests';
  end if;
end $$;

grant execute on function public.request_withdrawal(text, numeric, text) to authenticated;
