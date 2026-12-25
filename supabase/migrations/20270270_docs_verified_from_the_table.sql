-- ── `docs_verified` is the table's answer, not a list of five names ────────
-- His rule: «الالتزام هيحدده الادمن لكل الاوراق المطلوبة». The panel writes that
-- decision into `role_required_documents.required`, and `role_docs_complete`
-- reads it. `refresh_docs_verified` did not: it carried its own five names
-- (selfie, national_id, driving_license, vehicle_license, vehicle_photo) and
-- wrote `captain_profiles.docs_verified` from them.
--
-- That flag is what actually stops a captain working: `accept_request` raises
-- DOCS_NOT_APPROVED on it, the matching queries filter `cp.docs_verified = true`,
-- and the app's go-online gate reads it. So the admin could switch a paper off in
-- the panel and the captain would still be refused. This file removes the second
-- answer: the flag becomes the same function the role gate uses.
--
-- A captain holding the role is still the only thing this flag describes, so it
-- keeps its meaning; it now agrees with `user_roles.status`, which was already
-- derived from the table.

create or replace function public.refresh_docs_verified(p_captain uuid)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_bool boolean;
begin
  -- No profile row, no flag to write: the answer is still the rule's answer.
  v_bool := coalesce(public.role_docs_complete(p_captain, 'captain'::public.user_role), false);

  update public.captain_profiles
     set docs_verified = v_bool,
         -- Kept from the version this replaces: an unverified captain is not
         -- left flagged active.
         active = case when v_bool then active else false end
   where user_id = p_captain;

  return v_bool;
end $$;

revoke all on function public.refresh_docs_verified(uuid) from public, anon;
grant execute on function public.refresh_docs_verified(uuid) to authenticated;

comment on function public.refresh_docs_verified(uuid) is
  'captain_profiles.docs_verified = role_docs_complete(user, captain). The admin''s required/optional decision in role_required_documents is the only input; this function no longer carries a list of paper names.';

-- ── The people who are already on the wrong side of the old list ──────────
-- A captain whose papers the panel no longer requires may be sitting at
-- docs_verified = false for a paper nobody asks for any more, and he cannot
-- accept a trip because of it. Recompute every captain once, from the table.
do $$
declare
  r record;
begin
  for r in select user_id from public.captain_profiles loop
    perform public.refresh_docs_verified(r.user_id);
  end loop;
end $$;

-- ── The property ──────────────────────────────────────────────────────────
-- The function body must not name a document kind. If somebody puts a list back,
-- this fails instead of quietly overruling the panel again.
do $$
declare
  v_src text;
begin
  v_src := pg_get_functiondef('public.refresh_docs_verified(uuid)'::regprocedure);
  if v_src ~* '(selfie|national_id|driving_license|vehicle_license|vehicle_photo|commercial_license|tax_card|health_certificate)' then
    raise exception 'refresh_docs_verified still names document kinds';
  end if;
  if v_src !~* 'role_docs_complete' then
    raise exception 'refresh_docs_verified does not read role_docs_complete';
  end if;
end $$;
