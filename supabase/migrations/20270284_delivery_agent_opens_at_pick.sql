-- ── A مندوب works the moment he picks the role; his papers gate the work ────
-- His rule, 24 Dec 2026, 23:55: «شتغل على طول طبعا» — the role opens at pick and
-- documents are what stand between him and the work, not a person's approval.
--
-- `20270250` carried one exception, and it was ours, not his: `activate_role`
-- left `delivery_agent` at `pending` and opened a `role_activation_requests` row
-- for an admin to answer. Its own reason was that the role had no work-side
-- document gate — so removing the queue alone would let a courier with nothing
-- uploaded take parcels on the day he signs up. This file removes the queue and
-- puts the papers where the person was.

-- ── 1. The role opens at pick, like every other role ──────────────────────
-- Re-derived from the 20270250 body, which is the latest definition: only the
-- `v_status` decision changes, and the delivery-agent profile row is still
-- created so the service switch has somewhere to live.
create or replace function public.activate_role(p_role public.user_role)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  insert into public.user_roles (user_id, role, active, status)
  values (auth.uid(), p_role, false, 'approved')
  on conflict (user_id, role) do nothing;

  if p_role = 'captain' then
    insert into public.captain_profiles (user_id) values (auth.uid())
    on conflict (user_id) do nothing;
  elsif p_role = 'artisan' then
    insert into public.artisan_profiles (user_id) values (auth.uid())
    on conflict (user_id) do nothing;
  elsif p_role = 'delivery_agent' then
    -- No activation request any more: the papers decide when he can take work,
    -- and `my_delivery_agent_verified()` below is where they are read.
    insert into public.delivery_agent_profiles (user_id) values (auth.uid())
    on conflict (user_id) do nothing;
  end if;

  -- Kept from the version this replaces: a role whose papers are already
  -- approved is activated at once, and a suspended role is left suspended.
  perform public.sync_role_activation(auth.uid(), p_role);
end $$;

grant execute on function public.activate_role(public.user_role) to authenticated;

comment on function public.activate_role(public.user_role) is
  'Grants the role the moment it is picked — every role, including delivery_agent. Documents gate the work (my_delivery_agent_verified / refresh_docs_verified), never a person''s approval.';

-- ── 2. Nobody is left waiting behind a queue nothing writes any more ──────
-- The same move `20270250` made for the other roles: a `pending` row that no
-- admin will ever be shown is a person stuck at the door for no reason.
update public.user_roles
   set status = 'approved', updated_at = now()
 where status = 'pending'
   and role = 'delivery_agent';

update public.role_activation_requests
   set status = 'approved',
       reviewed_at = coalesce(reviewed_at, now()),
       updated_at = now()
 where status = 'pending'
   and role = 'delivery_agent';

-- ── 3. The papers are the gate now ────────────────────────────────────────
-- Same shape the captain's gate has after `20270270`: the role row says the
-- person holds the role, and the requirement table says whether his papers are
-- in. `role_docs_complete` reads `role_required_documents.required`, which the
-- admin edits in the panel, so what a مندوب owes is a decision and not a list.
create or replace function public.my_delivery_agent_verified()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.user_roles
     where user_id = auth.uid()
       and role = 'delivery_agent'
       and status = 'approved'
  )
  and public.role_docs_complete(auth.uid(), 'delivery_agent'::public.user_role);
$$;

grant execute on function public.my_delivery_agent_verified() to authenticated;

comment on function public.my_delivery_agent_verified() is
  'Holds the role and owes nothing: user_roles approved plus role_docs_complete(delivery_agent). The papers decide, not an admin approval.';

-- ── The properties ────────────────────────────────────────────────────────
do $$
declare
  v_src text;
  v_pending int;
begin
  -- The gate must read the requirement table, or the papers stop mattering.
  v_src := pg_get_functiondef('public.my_delivery_agent_verified()'::regprocedure);
  if v_src !~* 'role_docs_complete' then
    raise exception 'my_delivery_agent_verified does not read role_docs_complete';
  end if;
  if v_src ~* '(selfie|national_id|driving_license|vehicle_license|vehicle_photo)' then
    raise exception 'my_delivery_agent_verified names document kinds';
  end if;

  -- The pick must not write a queue row again.
  v_src := pg_get_functiondef('public.activate_role(public.user_role)'::regprocedure);
  if v_src ~* 'role_activation_requests' then
    raise exception 'activate_role still writes role_activation_requests';
  end if;

  select count(*) into v_pending
    from public.user_roles
   where role = 'delivery_agent' and status = 'pending';
  if v_pending <> 0 then
    raise exception 'delivery_agent: % roles still pending', v_pending;
  end if;
end $$;
