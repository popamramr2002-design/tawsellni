# Prepared, not applied

Migrations in this directory are **not** part of the record and **not** applied
anywhere. They sit outside `supabase/migrations` on purpose:

- a migration in the migrations directory is a migration that gets applied by
  accident — by a later run, or by `supabase db push` from a laptop;
- the replay job reads `supabase/migrations` only, so nothing here can fold
  undecided work into the schema fingerprint and make the comparison against
  production mean something other than "production versus the record".

Each file applies only on the owner's yes, and each says in its own header what
it changes and what it costs.

| File | What it does | Waiting on |
| --- | --- | --- |
| `20270143_panel_wiring.sql` | the switches from 20270124: helpers, `validate_promo`, feature-flag rows, shipment add-ons, tier colours, the dead `min_withdrawal` | one question: does the admin panel actually control these values? |
| `20270144_panel_prices.sql` | the money from 20270124: commission from `commission_rides`, طازة fees from settings | the same yes, plus its own: it reprices orders the moment it lands |
| `20270145_reconcile_functions_with_production.sql` | brings eight function bodies in the record up to what production actually runs | nothing — mechanical, production is the reference |
