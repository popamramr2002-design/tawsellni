-- 20270197_requests_policies_as_they_run.sql — the RLS on `requests` that the
-- database has actually been enforcing since 23 December
-- ═══════════════════════════════════════════════════════════════════════════
-- On 2026-12-25 the record and production were compared policy by policy, and
-- `requests` did not have two versions of one policy set. It had two different
-- sets, and the record's was the weaker one.
--
-- Production runs eight policies, and no migration in this repository creates
-- any of them: they were applied by hand during the security work of 23
-- December, when a guest's name and phone were found readable through the anon
-- key. The record still creates the three it replaced (`rider reads own
-- requests`, `rider creates requests`, `rider updates own requests`, from
-- 0002_rls, 0039, 0076, 20261207 and 20261216), and two of those three are
-- holes a rebuild would reopen on its first run:
--
--   1. `rider creates requests` is
--        INSERT ((rider_id = auth.uid()) OR (rider_id IS NULL))
--      Production's guest insert demands a name of at least three characters and
--      an Egyptian mobile matching ^01[0-9]{9}$:
--        INSERT ((rider_id IS NULL) AND guest_name IS NOT NULL AND
--                length(guest_name) >= 3 AND guest_phone IS NOT NULL AND
--                guest_phone ~ '^01[0-9]{9}$')
--      A rebuild from the record accepts an anonymous row with no name and no
--      phone at all.
--
--   2. `rider updates own requests` is
--        UPDATE ((rider_id = auth.uid()) OR (rider_id IS NULL) OR is_admin())
--      A guest request has rider_id IS NULL, so that predicate lets ANY
--      signed-in user update ANY guest request. Production has no such policy:
--      `requests_update_own` is rider_id = auth.uid() and `requests_update_admin`
--      is is_admin(), nothing else.
--
--   3. The third differs the other way, and it is just as important.
--      `rider reads own requests` shows an open request to a captain who passes
--      `my_captain_verified()` and a scheduled_at check. Production's
--      `requests_select_open_for_captains` gates the same rows on
--      `female_only_effective_for_request(id)` OR `i_am_female_verified()`.
--      The record's version would show a captain a request the rider asked to
--      keep female-only. He asked for that feature; the record does not have it.
--
-- So this file is not "capture what runs" for its own sake. It is the only
-- thing that stops a fresh environment from rebuilding the hole, and it is what
-- makes a baseline honest about policies: after it, the record and production
-- agree on who may read, create and change a ride request.
--
-- Everything below is production's own definition, read out of pg_policies.
-- It is idempotent: the policies are dropped by name and recreated, so running
-- it against production changes nothing but the catalog's timestamps.
-- ═══════════════════════════════════════════════════════════════════════════

-- ── 1. The three the record created, and production does not run ───────────
drop policy if exists "rider reads own requests" on public.requests;
drop policy if exists "rider creates requests" on public.requests;
drop policy if exists "rider updates own requests" on public.requests;

-- ── 2. The eight production runs ───────────────────────────────────────────
drop policy if exists requests_select_own on public.requests;
create policy requests_select_own on public.requests
  for select to authenticated
  using (rider_id = auth.uid());

drop policy if exists requests_select_admin on public.requests;
create policy requests_select_admin on public.requests
  for select to authenticated
  using (is_admin());

drop policy if exists requests_select_assigned_captain on public.requests;
create policy requests_select_assigned_captain on public.requests
  for select to authenticated
  using (
    exists (select 1 from public.trips t where t.request_id = requests.id and t.captain_id = auth.uid())
    or exists (select 1 from public.offers o where o.request_id = requests.id and o.captain_id = auth.uid())
  );

drop policy if exists requests_select_open_for_captains on public.requests;
create policy requests_select_open_for_captains on public.requests
  for select to authenticated
  using (
    status = any (array['searching'::request_status, 'offered'::request_status])
    and is_captain_visible(auth.uid())
    and (not female_only_effective_for_request(id) or i_am_female_verified())
  );

drop policy if exists requests_insert_own on public.requests;
create policy requests_insert_own on public.requests
  for insert to authenticated
  with check (rider_id = auth.uid());

drop policy if exists requests_insert_guest on public.requests;
create policy requests_insert_guest on public.requests
  for insert to anon
  with check (
    rider_id is null
    and guest_name is not null
    and length(guest_name) >= 3
    and guest_phone is not null
    and guest_phone ~ '^01[0-9]{9}$'
  );

drop policy if exists requests_update_own on public.requests;
create policy requests_update_own on public.requests
  for update to authenticated
  using (rider_id = auth.uid())
  with check (rider_id = auth.uid());

drop policy if exists requests_update_admin on public.requests;
create policy requests_update_admin on public.requests
  for update to authenticated
  using (is_admin())
  with check (is_admin());
