-- ═══════════════════════════════════════════════════════════════════════════
-- 20270383_order_number.sql — a short human-readable number per request
-- ═══════════════════════════════════════════════════════════════════════════
--
-- STATUS: new work, written against the schema in this repo. There is nothing
-- to "record": `requests.order_number` does not exist in production either —
-- a probe of the live project answers `42703 undefined column`, with a control
-- column answering `42501` in the same run, so the error is the column and not
-- the permission.
--
-- WHY IT IS SHAPED THIS WAY — the lesson that produced this file:
--
-- The first attempt at this used `row_number() over (order by created_at)`.
-- That is not an ordering, it is a numbering of whatever order the planner
-- happened to read, and it is not idempotent: run it twice on a table where
-- some rows already have a number and the second run re-numbers from 1 onto
-- rows that already hold 1..n. The unique index then rejects the run halfway
-- through, leaving a partially numbered table — which is exactly what the
-- partial-state test caught.
--
-- So: a sequence, not row_number. A sequence cannot collide with itself, the
-- backfill only touches rows that have no number, and the trigger only fills a
-- number that is missing. Every statement below can run any number of times.
--
-- The loop is used instead of a set-based UPDATE because it is the only way to
-- guarantee the numbers follow `created_at`: `nextval()` in a set-returning
-- expression is evaluated in an order Postgres does not promise.
--
-- NOT DONE HERE, deliberately: the guest read path returns a fixed column list
-- (`20270146_guest_read_path.sql`), so a guest will not see this number until
-- that function is changed. That is a product decision, not a security one.
-- ═══════════════════════════════════════════════════════════════════════════

-- ---------- 1. the column and its counter ----------
alter table public.requests add column if not exists order_number text;

create sequence if not exists public.request_order_number_seq;

comment on column public.requests.order_number is
  'Short human-readable number, TS-000123. Assigned once on insert by '
  'assign_request_order_number() and immutable afterwards. See 20270156.';

-- ---------- 2a. put the counter ahead of anything already numbered ----------
-- This runs BEFORE the backfill, not after, and the order is the whole point:
-- a partial earlier run can leave rows holding TS-000001..TS-000003 while the
-- sequence is still at 1, and the backfill would then hand 1..3 to other rows
-- and hit the unique index halfway through. Moving the counter first makes the
-- backfill safe on a table in any state.
do $$
declare
  v_max  bigint;
  v_last bigint;
begin
  select max(nullif(regexp_replace(order_number, '\D', '', 'g'), '')::bigint)
    into v_max
    from public.requests
   where order_number is not null;

  select last_value into v_last from public.request_order_number_seq;

  if v_max is not null and v_max > coalesce(v_last, 0) then
    perform setval('public.request_order_number_seq', v_max, true);
  end if;
end $$;

-- ---------- 2b. backfill, ordered and idempotent ----------
-- Only rows with no number, in chronological order, one nextval each. Running
-- this twice is a no-op because the second run finds no null rows.
do $$
declare
  r      record;
  v_next bigint;
begin
  for r in
    select id
      from public.requests
     where order_number is null
     order by created_at, id
  loop
    v_next := nextval('public.request_order_number_seq');
    update public.requests
       set order_number = 'TS-' || lpad(v_next::text, 6, '0')
     where id = r.id;
  end loop;
end $$;

-- ---------- 3. one number per request ----------
create unique index if not exists requests_order_number_key
  on public.requests (order_number)
  where order_number is not null;

-- ---------- 4. assign on insert ----------
create or replace function public.assign_request_order_number()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.order_number is null or btrim(new.order_number) = '' then
    new.order_number := 'TS-' || lpad(nextval('public.request_order_number_seq')::text, 6, '0');
  end if;
  return new;
end $$;

drop trigger if exists trg_assign_request_order_number on public.requests;
create trigger trg_assign_request_order_number
  before insert on public.requests
  for each row execute function public.assign_request_order_number();

-- ---------- 5. and never change afterwards ----------
-- A number a customer has been told is not a field that may be edited by a
-- later update — not by the app, not by the panel, not by a backfill that runs
-- twice.
create or replace function public.keep_request_order_number()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if old.order_number is not null and new.order_number is distinct from old.order_number then
    raise exception 'ORDER_NUMBER_IMMUTABLE'
      using hint = 'the order number is assigned once, on insert';
  end if;
  return new;
end $$;

drop trigger if exists trg_keep_request_order_number on public.requests;
create trigger trg_keep_request_order_number
  before update on public.requests
  for each row execute function public.keep_request_order_number();

revoke all on function public.assign_request_order_number() from public, anon, authenticated;
revoke all on function public.keep_request_order_number() from public, anon, authenticated;
revoke all on sequence public.request_order_number_seq from public, anon, authenticated;
