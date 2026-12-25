-- 20270255_order_chat_parties.sql
--
-- ═══════════════════════════════════════════════════════════════════════════
-- 20270178 built the conversation (`order_messages`) and the rules that keep a
-- pair private: a participant reads only the pairs they are in, the sender's
-- role is checked against the order rather than trusted from the app, and the
-- record is never deleted. What it did not leave behind is everything an app
-- screen needs to show that conversation. Two gaps, both real:
--
--   1. `order_messages` was never added to `supabase_realtime`. A table outside
--      the publication accepts the subscription and then stays silent — the
--      trap `0051_offers_realtime.sql` already wrote down — so a chat built on
--      it would read once, on open, and never update while it was open. The
--      panel's 15-second poll hid this; an app screen would not have.
--
--   2. The app has no way to learn who the other parties are. The customer
--      knows her own id and cannot read `kitchen_members` to find the cook's —
--      and must never be able to. One function answers with the parties of an
--      order to a party of that order: id, role, and the name each one shows
--      under. Never a phone number: a chat is not a directory, and the whole
--      point of the call work beside it is that numbers stop travelling.
--
-- Idempotent: re-running is a no-op.
-- ═══════════════════════════════════════════════════════════════════════════

create or replace function public.order_chat_parties(
  p_order_kind text,
  p_order_id uuid
) returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  me uuid := auth.uid();
begin
  if me is null or p_order_id is null then
    return '[]'::jsonb;
  end if;

  -- Only a party of this order (or the admin, who arbitrates) may ask who the
  -- parties are. A stranger gets an empty list, not a list of ids to write to.
  if public.order_party_role(p_order_kind, p_order_id, me) is null
     and not public.is_admin() then
    return '[]'::jsonb;
  end if;

  return (
    with parties as (
      select r.rider_id as user_id, 'customer'::text as role
        from public.requests r
       where p_order_kind = 'ride' and r.id = p_order_id
      union all
      select t.captain_id, 'courier'
        from public.trips t
       where p_order_kind = 'ride' and t.request_id = p_order_id
      union all
      select o.user_id, 'customer'
        from public.kitchen_orders o
       where p_order_kind = 'kitchen' and o.id = p_order_id
      union all
      select m.user_id, 'cook'
        from public.kitchen_orders o
        join public.kitchen_members m
          on m.kitchen_id = o.kitchen_id and m.role = 'owner'
       where p_order_kind = 'kitchen' and o.id = p_order_id
      union all
      select t.captain_id, 'courier'
        from public.kitchen_orders o
        join public.trips t on t.request_id = o.request_id
       where p_order_kind = 'kitchen' and o.id = p_order_id
      union all
      select s.rider_id, 'customer'
        from public.shipments s
       where p_order_kind = 'shipment' and s.id = p_order_id
      union all
      select s.carrier_id, 'courier'
        from public.shipments s
       where p_order_kind = 'shipment' and s.id = p_order_id
      union all
      select g.user_id, 'customer'
        from public.grocery_orders g
       where p_order_kind = 'grocery' and g.id = p_order_id
      union all
      select i.guardian_id, 'customer'
        from public.school_invoices i
       where p_order_kind = 'school' and i.id = p_order_id
    ), named as (
      select distinct on (p.user_id)
        p.user_id,
        p.role,
        coalesce(
          nullif(btrim(u.name), ''),
          case p.role
            when 'cook' then 'الطباخة'
            when 'courier' then 'المندوب'
            else 'العميل'
          end
        ) as name
      from parties p
      join public.users u on u.id = p.user_id
      where p.user_id is not null
      order by p.user_id, p.role
    )
    select coalesce(
      jsonb_agg(
        jsonb_build_object('user_id', named.user_id, 'role', named.role, 'name', named.name)
        order by case named.role when 'cook' then 1 when 'courier' then 2 else 0 end
      ),
      '[]'::jsonb
    )
    from named
  );
end;
$$;

comment on function public.order_chat_parties(text, uuid) is
  'The parties of one order — id, role, display name — answered only to a party of that order or the admin. The app''s chat needs the other side''s id to address a message; it never needs a number.';

revoke execute on function public.order_chat_parties(text, uuid) from anon;
grant execute on function public.order_chat_parties(text, uuid) to authenticated;

-- ── The table the app streams has to be in the publication ────────────────
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (
       select 1 from pg_publication_tables
        where pubname = 'supabase_realtime'
          and schemaname = 'public'
          and tablename = 'order_messages'
     )
  then
    alter publication supabase_realtime add table public.order_messages;
  end if;
end $$;
