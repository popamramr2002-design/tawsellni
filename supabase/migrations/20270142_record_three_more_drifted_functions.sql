-- ═══════════════════════════════════════════════════════════════════════════
-- 20270142_record_three_more_drifted_functions.sql — three more production has
-- and the record does not
-- ═══════════════════════════════════════════════════════════════════════════
-- Same act as 20270141: these are live and nothing in this repository creates
-- them. Bodies read from production on 2026-12-23. No existing file is edited,
-- and nothing about their behaviour is invented.
--
-- Every other name the replay reports as production-only belongs to an
-- extension — postgis, pg_trgm — and is the platform's, not this application's.
-- These three are the whole application-side remainder.
-- ═══════════════════════════════════════════════════════════════════════════

-- get_guest_request: production has it, no migration creates it.
CREATE OR REPLACE FUNCTION public.get_guest_request(p_id uuid)
 RETURNS SETOF requests
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select *
    from public.requests r
   where r.id = p_id
     and r.rider_id is null
     and r.guest_phone is not null;
$function$;

-- is_captain_visible: production has it, no migration creates it.
CREATE OR REPLACE FUNCTION public.is_captain_visible(p_user uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select coalesce((
    select cp.docs_verified
      from public.captain_profiles cp
     where cp.user_id = p_user
  ), false)
  and exists (
    select 1 from public.user_roles r
     where r.user_id = p_user and r.role = 'captain' and r.status = 'approved'
  );
$function$;

-- is_eligible_captain: production has it, no migration creates it.
CREATE OR REPLACE FUNCTION public.is_eligible_captain(p_user uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select public.is_captain_visible(p_user)
     and coalesce((select cp.is_online and cp.active from public.captain_profiles cp where cp.user_id = p_user), false);
$function$;
