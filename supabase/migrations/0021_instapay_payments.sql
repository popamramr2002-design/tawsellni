-- InstaPay as a third manual payment method next to Vodafone Cash and Etisalat Cash.
--
-- The platform publishes one InstaPay address (an IPA such as `name@instapay`, or a
-- mobile number). Users transfer to it, attach the receipt screenshot and wait for
-- admin approval, exactly like the cash wallets. The admin can hide any method by
-- removing it from app_settings.payments -> enabled; the app only shows the enabled
-- ones in deposits, withdrawals and the rewards-number screen.

-- ---------- platform InstaPay destination ----------
update public.app_settings
   set value = value
     || jsonb_build_object(
          'instapay_address',
          coalesce(value ->> 'instapay_address', 'platform@instapay')
        )
     || jsonb_build_object(
          'enabled',
          case
            when not (value ? 'enabled') then '["vodafone_cash","etisalat_cash","instapay"]'::jsonb
            when (value -> 'enabled') @> '["instapay"]'::jsonb then value -> 'enabled'
            else (value -> 'enabled') || '["instapay"]'::jsonb
          end
        ),
       updated_at = now()
 where key = 'payments';

-- ---------- allow instapay in the request tables ----------
alter table public.topup_requests
  drop constraint if exists topup_requests_provider_check;
alter table public.topup_requests
  add constraint topup_requests_provider_check
  check (provider in ('vodafone_cash', 'etisalat_cash', 'instapay'));

alter table public.withdrawal_requests
  drop constraint if exists withdrawal_requests_provider_check;
alter table public.withdrawal_requests
  add constraint withdrawal_requests_provider_check
  check (provider in ('vodafone_cash', 'etisalat_cash', 'instapay'));
