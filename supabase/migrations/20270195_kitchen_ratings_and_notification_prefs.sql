-- 20270195_kitchen_ratings_and_notification_prefs.sql — two tables the record
-- never had
-- ═══════════════════════════════════════════════════════════════════════════
-- Measured on 2026-12-25 against the live database: of 97 tables in production,
-- exactly two are created by no migration in this repository, and the two
-- functions below are the only functions in production that no file defines.
-- This is the whole table-level gap between the record and what serves
-- customers. (A third table looked missing in a fingerprint comparison,
-- `spatial_ref_sys`; it is PostGIS's own and not ours.)
--
-- Both tables are written by the app: `kitchen_ratings` holds a customer's stars
-- for a delivered order, `user_notification_prefs` holds which notifications a
-- user wants. A rebuild from this repository would have produced an app whose
-- ratings screen and notification settings both fail with PGRST205, and nothing
-- in CI would have said so.
--
-- Everything is idempotent: `create table if not exists`, constraints added
-- only when absent, policies dropped and recreated, `create or replace
-- function`. Replaying it against production was tested and changes nothing.
-- ═══════════════════════════════════════════════════════════════════════════

-- ── 1. kitchen_ratings ─────────────────────────────────────────────────────
create table if not exists public.kitchen_ratings (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null,
  kitchen_id uuid not null,
  user_id uuid not null,
  stars integer not null,
  comment text,
  created_at timestamp with time zone not null default now()
);

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'kitchen_ratings_kitchen_id_fkey') then
    alter table public.kitchen_ratings
      add constraint kitchen_ratings_kitchen_id_fkey foreign key (kitchen_id)
      references public.kitchens (id) on delete cascade;
  end if;
  if not exists (select 1 from pg_constraint where conname = 'kitchen_ratings_order_id_fkey') then
    alter table public.kitchen_ratings
      add constraint kitchen_ratings_order_id_fkey foreign key (order_id)
      references public.kitchen_orders (id) on delete cascade;
  end if;
  if not exists (select 1 from pg_constraint where conname = 'kitchen_ratings_user_id_fkey') then
    alter table public.kitchen_ratings
      add constraint kitchen_ratings_user_id_fkey foreign key (user_id)
      references public.users (id) on delete cascade;
  end if;
  if not exists (select 1 from pg_constraint where conname = 'kitchen_ratings_order_id_user_id_key') then
    alter table public.kitchen_ratings
      add constraint kitchen_ratings_order_id_user_id_key unique (order_id, user_id);
  end if;
  if not exists (select 1 from pg_constraint where conname = 'kitchen_ratings_stars_check') then
    alter table public.kitchen_ratings
      add constraint kitchen_ratings_stars_check check (stars >= 1 and stars <= 5);
  end if;
end $$;

create index if not exists kitchen_ratings_kitchen_idx on public.kitchen_ratings (kitchen_id);

alter table public.kitchen_ratings enable row level security;

drop policy if exists "a customer rates her own delivered order" on public.kitchen_ratings;
create policy "a customer rates her own delivered order" on public.kitchen_ratings
  for insert with check (
    user_id = auth.uid()
    and exists (
      select 1 from public.kitchen_orders o
       where o.id = order_id and o.user_id = auth.uid()
    )
  );

drop policy if exists "a customer reads her own kitchen rating" on public.kitchen_ratings;
create policy "a customer reads her own kitchen rating" on public.kitchen_ratings
  for select using (user_id = auth.uid() or is_admin());

-- No anon grant: a rating is a signed-in customer's row.
grant select, insert, update, delete, truncate, references, trigger, maintain
  on public.kitchen_ratings to authenticated, service_role;

-- ── 2. user_notification_prefs ─────────────────────────────────────────────
create table if not exists public.user_notification_prefs (
  user_id uuid not null,
  kinds jsonb not null default '{}'::jsonb,
  updated_at timestamp with time zone not null default now()
);

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'user_notification_prefs_pkey') then
    alter table public.user_notification_prefs
      add constraint user_notification_prefs_pkey primary key (user_id);
  end if;
  if not exists (select 1 from pg_constraint where conname = 'user_notification_prefs_user_id_fkey') then
    alter table public.user_notification_prefs
      add constraint user_notification_prefs_user_id_fkey foreign key (user_id)
      references public.users (id) on delete cascade;
  end if;
end $$;

alter table public.user_notification_prefs enable row level security;

drop policy if exists "own notification prefs" on public.user_notification_prefs;
create policy "own notification prefs" on public.user_notification_prefs
  for all using (user_id = auth.uid());

grant select, insert, update, delete, truncate, references, trigger, maintain
  on public.user_notification_prefs to anon, authenticated, service_role;

-- ── 3. The two functions production runs ───────────────────────────────────
CREATE OR REPLACE FUNCTION public.kitchen_rating(p_kitchen_id uuid)
 RETURNS TABLE(ratings_count integer, avg_stars numeric)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select count(*)::int,
         round(avg(stars)::numeric, 2)
    from public.kitchen_ratings
   where kitchen_id = p_kitchen_id;
$function$;

CREATE OR REPLACE FUNCTION public.set_kitchen_hours(p_kitchen_id uuid, p_days jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
                declare
                  v_day jsonb;
                    v_weekday integer;
                      v_opens time;
                        v_closes time;
                          v_count integer := 0;
                          begin
                            if not (is_admin() or is_kitchen_member(p_kitchen_id)) then
                                return jsonb_build_object('error', 'unauthorized');
                                  end if;
                                    if not exists (select 1 from public.kitchens where id = p_kitchen_id) then
                                        return jsonb_build_object('error', 'kitchen_not_found');
                                          end if;
                                            if p_days is null or jsonb_typeof(p_days) <> 'array' then
                                                return jsonb_build_object('error', 'invalid_days');
                                                  end if;

                                                    -- Validate everything before deleting anything: a half-applied week is a
                                                      -- kitchen that is closed on a day she cooks.
                                                        for v_day in select * from jsonb_array_elements(p_days) loop
                                                            begin
                                                                  v_weekday := (v_day->>'weekday')::integer;
                                                                        v_opens := (v_day->>'opens_at')::time;
                                                                              v_closes := (v_day->>'closes_at')::time;
                                                                                  exception when others then
                                                                                        return jsonb_build_object('error', 'invalid_day', 'day', v_day);
                                                                                            end;
                                                                                                if v_weekday is null or v_weekday < 0 or v_weekday > 6 then
                                                                                                      return jsonb_build_object('error', 'invalid_weekday', 'day', v_day);
                                                                                                          end if;
                                                                                                              if v_opens is null or v_closes is null then
                                                                                                                    return jsonb_build_object('error', 'invalid_hours', 'day', v_day);
                                                                                                                        end if;
                                                                                                                            if v_opens = v_closes then
                                                                                                                                  -- A zero-length window is a day she does not cook, and the way to say that
                                                                                                                                        -- is to leave the day out.
                                                                                                                                              return jsonb_build_object('error', 'empty_window', 'day', v_day);
                                                                                                                                                  end if;
                                                                                                                                                    end loop;

                                                                                                                                                      delete from public.kitchen_hours where kitchen_id = p_kitchen_id;

                                                                                                                                                        for v_day in select * from jsonb_array_elements(p_days) loop
                                                                                                                                                            insert into public.kitchen_hours (kitchen_id, weekday, opens_at, closes_at)
                                                                                                                                                                values (
                                                                                                                                                                      p_kitchen_id,
                                                                                                                                                                            (v_day->>'weekday')::integer,
                                                                                                                                                                                  (v_day->>'opens_at')::time,
                                                                                                                                                                                        (v_day->>'closes_at')::time
                                                                                                                                                                                            )
                                                                                                                                                                                                on conflict (kitchen_id, weekday) do update
                                                                                                                                                                                                      set opens_at = excluded.opens_at,
                                                                                                                                                                                                                closes_at = excluded.closes_at;
                                                                                                                                                                                                                    v_count := v_count + 1;
                                                                                                                                                                                                                      end loop;

                                                                                                                                                                                                                        return jsonb_build_object('kitchen_id', p_kitchen_id, 'days', v_count);
                                                                                                                                                                                                                        end $function$;
