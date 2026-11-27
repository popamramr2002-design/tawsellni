-- The rider's chosen payment method now travels with the request instead of
-- living only in the in-memory draft, so the offers screen, the trip and the
-- wallet settlement all see the same choice.
alter table requests
  add column if not exists payment_method text not null default 'cash';

alter table requests drop constraint if exists requests_payment_method_check;
alter table requests add constraint requests_payment_method_check
  check (payment_method in ('cash', 'wallet', 'card'));
