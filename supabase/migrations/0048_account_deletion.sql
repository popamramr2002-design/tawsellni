-- Phase 12 Part F follow-up — GDPR account deletion (closes DEBT-043).
--
-- 0046's design note asked for three things: a flag, a disabled auth user and a
-- hard-delete job. All three fit in Postgres, so no Edge Function and no
-- service key are needed:
--
--   1. `delete_my_account()` — the caller deletes *themselves* (no user id in
--      the signature, so there is nothing to spoof). It marks the row, cancels
--      live rides, drops the 2FA factor, deletes every auth session and bans
--      the auth user, so the phone in a stolen session stops working at once.
--   2. A 30-day grace window: the row and its identifiers are kept so support
--      can restore the account (`admin_restore_account`) without re-collecting
--      anything. Nothing serves that data meanwhile: the sessions are gone and
--      the auth user is banned.
--   3. `purge_deleted_accounts()` — after the window it deletes the auth user,
--      which cascades through every `references auth.users` row. A row pinned
--      by `trips.captain_id ... on delete restrict` (financial history) is not
--      deleted: its identifiers are erased and it stays as an anonymised
--      tombstone, which is the lawful-retention case, not a silent failure.
--
-- `users.status` already documented a `deleted` value since 0001; this adds the
-- timestamp that makes it actionable.

-- ---------- 1. columns ----------
alter table public.users
  add column if not exists deleted_at timestamptz,
  add column if not exists deletion_reason text;

create index if not exists users_deleted_at_idx
  on public.users (deleted_at)
  where deleted_at is not null;

comment on column public.users.deleted_at is
  'Set by delete_my_account(). Purged (or tombstoned) after 30 days by purge_deleted_accounts().';

-- ---------- 2. self-service deletion ----------
create or replace function public.delete_my_account(p_reason text default null)
returns jsonb
language plpgsql volatile security definer set search_path = public, extensions as $$
declare
  v_user uuid := auth.uid();
  v_at timestamptz := now();
  v_cancelled int := 0;
begin
  if v_user is null then
    raise exception 'not_authenticated' using errcode = '42501';
  end if;

  -- An admin deletes through the dashboard, after handing over the role: a
  -- self-delete here would remove the only account able to restore anybody.
  if exists (select 1 from public.users where id = v_user and role = 'admin') then
    raise exception 'admin_account_cannot_self_delete' using errcode = 'P0001';
  end if;

  update public.users
     set status = 'deleted',
         deleted_at = coalesce(deleted_at, v_at),
         deletion_reason = nullif(trim(coalesce(p_reason, '')), ''),
         push_token = null,
         updated_at = now()
   where id = v_user;

  -- Live rides must not keep a captain driving to a closed account.
  update public.requests
     set status = 'cancelled'
   where rider_id = v_user
     and status in ('searching', 'offered', 'accepted', 'in_progress');
  get diagnostics v_cancelled = row_count;

  update public.captain_profiles set active = false where user_id = v_user;
  delete from public.user_two_factor where user_id = v_user;

  -- End every device: refresh tokens cascade from the sessions.
  delete from auth.sessions where user_id = v_user;
  update auth.users set banned_until = 'infinity' where id = v_user;

  return jsonb_build_object(
    'deleted_at', v_at,
    'cancelled_requests', v_cancelled,
    'grace_days', 30
  );
end $$;

revoke all on function public.delete_my_account(text) from public, anon;
grant execute on function public.delete_my_account(text) to authenticated;

-- ---------- 3. restore during the grace window ----------
create or replace function public.admin_restore_account(p_user_id uuid)
returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare
  v_row public.users;
begin
  if auth.uid() is null or not public.is_admin() then
    raise exception 'not_admin' using errcode = '42501';
  end if;

  select * into v_row from public.users where id = p_user_id for update;
  if not found then
    raise exception 'user_not_found' using errcode = 'P0002';
  end if;
  if v_row.deleted_at is null then
    raise exception 'account_is_not_deleted' using errcode = 'P0001';
  end if;

  update public.users
     set status = 'active',
         deleted_at = null,
         deletion_reason = null,
         updated_at = now()
   where id = p_user_id;
  update auth.users set banned_until = null where id = p_user_id;

  return jsonb_build_object('user_id', p_user_id, 'restored', true);
end $$;

revoke all on function public.admin_restore_account(uuid) from public, anon;
grant execute on function public.admin_restore_account(uuid) to authenticated;

-- ---------- 4. hard delete after the grace window ----------
create or replace function public.purge_deleted_accounts(p_grace_days int default 30)
returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare
  rec record;
  v_purged int := 0;
  v_tombstoned int := 0;
begin
  for rec in
    select id from public.users
     where deleted_at is not null
       and deleted_at < now() - make_interval(days => greatest(coalesce(p_grace_days, 30), 0))
  loop
    begin
      -- Cascades public.users and every other `references auth.users` row.
      delete from auth.users where id = rec.id;
      v_purged := v_purged + 1;
    exception when foreign_key_violation then
      -- Financial history pins the row (trips.captain_id is ON DELETE RESTRICT).
      -- Keep the settlement trail, erase the person.
      update public.users
         set name = 'حساب محذوف',
             photo_url = null,
             push_token = null,
             phone = 'deleted-' || replace(rec.id::text, '-', ''),
             deletion_reason = 'purged_tombstone',
             -- Leaves the purge window: the next run must not retry a delete
             -- the FK will always refuse. `status` stays 'deleted'.
             deleted_at = null,
             updated_at = now()
       where id = rec.id;
      v_tombstoned := v_tombstoned + 1;
    end;
  end loop;

  return jsonb_build_object('purged', v_purged, 'tombstoned', v_tombstoned);
end $$;

revoke all on function public.purge_deleted_accounts(int) from public, anon, authenticated;

-- Daily at 04:00 when pg_cron is installed (same guard as 0045: available on the
-- project, not installed there).
do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule(
      'purge-deleted-accounts',
      '0 4 * * *',
      'select public.purge_deleted_accounts()'
    );
  end if;
end $$;

comment on function public.purge_deleted_accounts(int) is
  'Deletes auth users 30 days after delete_my_account(); rows pinned by financial history are anonymised instead. Scheduled daily at 04:00 when pg_cron is installed.';
