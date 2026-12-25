-- 20270248_policies_match_production.sql
--
-- The last of the record's drift from production: row level security and ten
-- policies. Every one of these is production's own definition, generated from
-- pg_policies rather than retyped, and every helper they call - is_admin(),
-- rider_owns_request(), my_captain_verified() - already exists in this
-- repository, so a database rebuilt from these files can evaluate them.
--
-- Nothing here is looser than the record was for an ordinary signed-in person.
-- Production is the later version in each case: it adds is_admin() to five
-- read policies (wider for admins, unchanged for everyone else), adds a
-- WITH CHECK to the notification-preference policy so a row cannot be written
-- for somebody else, and adds my_captain_verified() to the school-seat read,
-- which makes that one TIGHTER for captains.
--
-- The one that is not a refinement:
--   delivery_codes had RLS enabled in production and disabled in the record.
--   A database rebuilt from this repository served delivery codes with no row
--   security at all, and a delivery code is what stands between a captain and a
--   free meal. It is enabled below, with the policy that scopes it.
--
-- Applied to production this is a no-op by construction: it drops each policy
-- and recreates it with the definition production already has.

alter table public.delivery_codes enable row level security;

drop policy if exists app_settings_public_write on public.app_settings;
create policy app_settings_public_write on public.app_settings as permissive for ALL to anon,authenticated using (false) with check (false);
drop policy if exists "read own delivery agent profile" on public.delivery_agent_profiles;
create policy "read own delivery agent profile" on public.delivery_agent_profiles as permissive for SELECT  using ((user_id = auth.uid()));
drop policy if exists "rider reads own delivery code" on public.delivery_codes;
create policy "rider reads own delivery code" on public.delivery_codes as permissive for SELECT to authenticated using ((is_admin() OR (EXISTS ( SELECT 1 FROM requests r WHERE ((r.id = delivery_codes.request_id) AND (r.rider_id = auth.uid()))))));
drop policy if exists "a customer rates her own delivered order" on public.kitchen_ratings;
create policy "a customer rates her own delivered order" on public.kitchen_ratings as permissive for INSERT to authenticated with check (((user_id = auth.uid()) AND (EXISTS ( SELECT 1 FROM kitchen_orders o WHERE ((o.id = kitchen_ratings.order_id) AND (o.user_id = auth.uid()) AND (o.kitchen_id = kitchen_ratings.kitchen_id) AND (o.status = ANY (ARRAY['delivered'::text, 'completed'::text])))))));
drop policy if exists "read offers" on public.offers;
create policy "read offers" on public.offers as permissive for SELECT  using (((captain_id = auth.uid()) OR is_admin() OR rider_owns_request(request_id)));
drop policy if exists request_status_history_read on public.request_status_history;
create policy request_status_history_read on public.request_status_history as permissive for SELECT to authenticated using ((is_admin() OR (EXISTS ( SELECT 1 FROM requests r WHERE ((r.id = request_status_history.request_id) AND (r.rider_id = auth.uid())))) OR (EXISTS ( SELECT 1 FROM trips t WHERE ((t.request_id = request_status_history.request_id) AND (t.captain_id = auth.uid()))))));
drop policy if exists "guardians and captains read school seats" on public.school_subscriptions;
create policy "guardians and captains read school seats" on public.school_subscriptions as permissive for SELECT to authenticated using (((guardian_id = auth.uid()) OR (captain_id = auth.uid()) OR is_admin() OR ((captain_id IS NULL) AND (status = ANY (ARRAY['pending'::school_subscription_status, 'active'::school_subscription_status])) AND my_captain_verified())));
drop policy if exists "read trip location" on public.trip_locations;
create policy "read trip location" on public.trip_locations as permissive for SELECT  using ((EXISTS ( SELECT 1 FROM (trips t JOIN requests r ON ((r.id = t.request_id))) WHERE ((t.id = trip_locations.trip_id) AND ((t.captain_id = auth.uid()) OR (r.rider_id = auth.uid()) OR is_admin())))));
drop policy if exists "read trips" on public.trips;
create policy "read trips" on public.trips as permissive for SELECT  using (((captain_id = auth.uid()) OR is_admin() OR rider_owns_request(request_id)));
drop policy if exists "own notification prefs" on public.user_notification_prefs;
create policy "own notification prefs" on public.user_notification_prefs as permissive for ALL to authenticated using ((user_id = auth.uid())) with check ((user_id = auth.uid()));
