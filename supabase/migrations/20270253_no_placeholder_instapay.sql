-- 20270253_no_placeholder_instapay.sql — an address nobody owns is not an address
--
-- 0021 seeded `app_settings.payments.instapay_address` as 'platform@instapay'
-- so the panel had something to show in its field. That placeholder is a
-- destination a customer can be told to send money to, and nobody would ever
-- receive it.
--
-- It stayed through 20270251 on purpose: the wallet top-up screen reads the same
-- row, and blanking it there would have left a card with an empty address under
-- a button. That screen now filters providers by whether they have a
-- destination (`PaymentSettings.activeProviders`) and shows an honest empty
-- state when none does, so the placeholder can go.
--
-- Empty means unset, everywhere:
--   * the admin panel keeps an empty field until the owner types an address;
--   * the wallet top-up screen drops InstaPay from its list;
--   * the kitchen checkout hides the InstaPay chip.

update public.app_settings
   set value = jsonb_set(value, '{instapay_address}', '""'::jsonb),
       updated_at = now()
 where key = 'payments'
   and value ->> 'instapay_address' = 'platform@instapay';

comment on table public.app_settings is
  'Panel-owned values. `payments.instapay_address` empty means the owner has not set a destination: no screen may print a placeholder, a phone number or a default in its place.';
