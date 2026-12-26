-- Item 85: «cash allowed» is a per-person permission.
--
-- Today cash is offered to every customer and nothing on the server cares, so
-- the only thing standing between a customer the admin has stopped taking cash
-- from and a cash order is a button in the app. This adds the flag the admin
-- switches per person, and the guard that makes it real: a request that says
-- cash for a customer who is not allowed it is refused by the database, not
-- just hidden by the screen.
--
-- Default true: every existing customer keeps paying cash exactly as they do
-- today, and nothing changes until the admin turns it off for someone.

alter table public.users
  add column if not exists cash_allowed boolean not null default true;

comment on column public.users.cash_allowed is
  'Whether this customer may pay cash. Off hides the cash option in the app and the database refuses a cash request from them.';

-- ---------- the guard ----------
-- One function for both tables. `requests` calls its customer `rider_id` and
-- `kitchen_orders` calls it `user_id`, so the id is read off the row rather
-- than from a field name that is only true for one of them; a request with no
-- account behind it (a guest booking) has nothing to gate and passes.
create or replace function public.enforce_cash_allowed()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  customer uuid;
  allowed boolean;
begin
  if new.payment_method is distinct from 'cash' then
    return new;
  end if;
  customer := coalesce((to_jsonb(new) ->> 'rider_id')::uuid,
                       (to_jsonb(new) ->> 'user_id')::uuid);
  if customer is null then
    return new;
  end if;
  select u.cash_allowed into allowed
    from public.users u
   where u.id = customer;
  -- No row, or a null flag, reads as allowed: an old row or an older build
  -- must never take cash away from everyone at once.
  if allowed is false then
    raise exception 'cash_not_allowed' using errcode = 'check_violation';
  end if;
  return new;
end $$;

comment on function public.enforce_cash_allowed() is
  'Refuses a cash request from a customer whose users.cash_allowed is off (item 85).';

drop trigger if exists trg_enforce_cash_allowed on public.requests;
create trigger trg_enforce_cash_allowed
  before insert or update of payment_method on public.requests
  for each row execute function public.enforce_cash_allowed();

-- The kitchen orders carry the same choice and the same rule.
drop trigger if exists trg_enforce_cash_allowed_kitchen on public.kitchen_orders;
create trigger trg_enforce_cash_allowed_kitchen
  before insert or update of payment_method on public.kitchen_orders
  for each row execute function public.enforce_cash_allowed();
