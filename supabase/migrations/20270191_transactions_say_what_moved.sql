-- `transactions` holds two kinds of row, and until now nothing said which.
--
-- Rows that MOVED a balance: `commission` (a debit on the captain),
-- `topup`, `adjustment` (the rider's wallet payment, and the captain's parcel
-- payments), `withdrawal`.
-- Rows that only DESCRIBE money: `trip_earning` records what the captain
-- collected in cash from the rider. That cash never touches the platform, so the
-- wallet is not credited and the balance does not move.
--
-- Summing the table therefore answers no question correctly: it mixes the two.
-- That is what made 995.20 of balances sit beside 92.40 of rows and look like a
-- discrepancy. It was two different questions answered by one column.
--
-- `affects_balance` makes the distinction explicit so a screen or a report can
-- sum one kind and show the other as information.
alter table public.transactions
  add column if not exists affects_balance boolean not null default true;

comment on column public.transactions.affects_balance is
  'True when this row changed wallets.balance. False when it only describes cash that never touched the platform (trip_earning). Never sum across both.';

-- The one type that describes rather than moves.
update public.transactions
   set affects_balance = false
 where type = 'trip_earning'
   and affects_balance is distinct from false;
