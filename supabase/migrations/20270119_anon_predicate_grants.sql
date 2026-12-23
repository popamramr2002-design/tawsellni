-- ═══════════════════════════════════════════════════════════════════════════
-- 20270119_anon_predicate_grants.sql — the five predicates anon policies call
-- ═══════════════════════════════════════════════════════════════════════════
-- 20270117 revoked anon from 78 definer functions and kept the three the
-- signed-out app needs. That left five tables broken for anon: their policies
-- are evaluated for every role and call a predicate that had just lost its
-- grant, so an anon query returned 42501 instead of an empty result — the same
-- "error instead of empty" defect as the kitchen policies.
--
-- Postgres evaluates every permissive policy's expression rather than
-- short-circuiting, so a policy that mentions a function the caller cannot
-- execute fails the whole query. These five grants restore the previous
-- behaviour exactly: each predicate answers false without a session, so
-- nothing is disclosed. Verified by running the full anon sweep over every
-- table afterwards: no function-permission errors, same 15 readable tables.
-- ═══════════════════════════════════════════════════════════════════════════

grant execute on function public.is_admin() to anon;
grant execute on function public.my_captain_verified() to anon;
grant execute on function public.rider_owns_request(uuid) to anon;
grant execute on function public.is_trip_counterpart(uuid) to anon;
grant execute on function public.captain_offered_to_rider(uuid) to anon;
