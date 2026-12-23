-- Phase 12 Part F follow-up — admin 2FA, end to end.
--
-- 0046 stored the secret and exposed `admin_2fa_status()`, but nothing could
-- enrol, verify or disable a factor, and nothing enforced it. This migration
-- closes that gap **without adding an Edge Function or a service key**:
--
--   * TOTP is computed and checked in Postgres with pgcrypto, so the secret
--     never leaves the database and no client can mint a code;
--   * recovery codes are stored as SHA-256 hashes and are consumed on use;
--   * five wrong codes lock the factor for 15 minutes, and a code that was
--     already used cannot be replayed (`last_step`);
--   * `is_admin()` — the function every admin RLS policy calls (155 call sites)
--     now also requires a factor verified in the last 12 hours, **once the
--     admin has confirmed one**. An admin who never enrolled keeps working, so
--     enrolment is opt-in and cannot brick the dashboard; an admin who did
--     enrol cannot read or write admin data with a stolen password alone.
--
-- `is_admin_role()` is the role-only check used by the enrolment paths, so a
-- locked-out admin can still verify or disable their own factor.
--
-- Session issuance itself is still password-only (Supabase Auth decides that);
-- what 2FA protects here is the data. A login proxy that withholds the session
-- needs a deployed Edge Function — recorded as DEBT-046.

-- ---------- 1. role-only helper + enforced is_admin() ----------
create or replace function public.is_admin_role()
returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select role = 'admin' from public.users where id = auth.uid()), false);
$$;

comment on function public.is_admin_role() is
  'Admin role only, ignoring 2FA state. Used by the 2FA enrolment RPCs so a locked-out admin can recover.';

create or replace function public.is_admin()
returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((
    select u.role = 'admin'
      and (
        -- Never enrolled: behave exactly as before (opt-in, no lockout).
        not exists (
          select 1 from public.user_two_factor t
           where t.user_id = u.id and t.confirmed_at is not null
        )
        -- Enrolled: a factor verified within the window is required.
        or exists (
          select 1 from public.user_two_factor t
           where t.user_id = u.id
             and t.confirmed_at is not null
             and t.last_used_at > now() - interval '12 hours'
        )
      )
    from public.users u
   where u.id = auth.uid()
  ), false);
$$;

comment on function public.is_admin() is
  'Admin role AND (no confirmed second factor OR one verified in the last 12h). Every admin RLS policy goes through this.';

-- ---------- 2. storage for the enrolment state ----------
alter table public.user_two_factor
  add column if not exists failed_attempts int not null default 0,
  add column if not exists locked_until timestamptz,
  add column if not exists last_step bigint;

comment on column public.user_two_factor.last_step is
  'TOTP time-step of the last accepted code: a replay inside the same 30s window is rejected.';

-- ---------- 3. TOTP primitives (not callable by clients) ----------
-- RFC 4648 base32, the alphabet every authenticator app expects.
create or replace function public._base32(p_bytes bytea)
returns text
language plpgsql immutable as $$
declare
  alphabet constant text := 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
  out text := '';
  buffer int := 0;
  bits int := 0;
begin
  for i in 0 .. length(p_bytes) - 1 loop
    buffer := (buffer << 8) | get_byte(p_bytes, i);
    bits := bits + 8;
    while bits >= 5 loop
      bits := bits - 5;
      out := out || substr(alphabet, ((buffer >> bits) & 31) + 1, 1);
    end loop;
    -- Drop the bits already emitted: without this the int overflows on byte 4.
    buffer := buffer & ((1 << bits) - 1);
  end loop;
  if bits > 0 then
    out := out || substr(alphabet, ((buffer << (5 - bits)) & 31) + 1, 1);
  end if;
  return out;
end $$;

create or replace function public._base32_decode(p_secret text)
returns bytea
language plpgsql immutable as $$
declare
  alphabet constant text := 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
  clean text := upper(regexp_replace(coalesce(p_secret, ''), '[^A-Za-z2-7]', '', 'g'));
  out bytea := '\x'::bytea;
  buffer int := 0;
  bits int := 0;
  idx int;
begin
  for i in 1 .. length(clean) loop
    idx := position(substr(clean, i, 1) in alphabet);
    if idx = 0 then continue; end if;
    buffer := (buffer << 5) | (idx - 1);
    bits := bits + 5;
    if bits >= 8 then
      bits := bits - 8;
      out := out || set_byte('\x00'::bytea, 0, (buffer >> bits) & 255);
      buffer := buffer & ((1 << bits) - 1);
    end if;
  end loop;
  return out;
end $$;

-- HOTP/TOTP value for one time step (RFC 4226 dynamic truncation).
create or replace function public._totp_at(p_key bytea, p_step bigint)
returns text
language plpgsql immutable security definer set search_path = public, extensions as $$
declare
  v_msg bytea := decode(lpad(to_hex(p_step), 16, '0'), 'hex');
  v_hash bytea := hmac(v_msg, p_key, 'sha1');
  v_offset int := get_byte(v_hash, 19) & 15;
  v_bin bigint := ((get_byte(v_hash, v_offset) & 127)::bigint << 24)
                | (get_byte(v_hash, v_offset + 1)::bigint << 16)
                | (get_byte(v_hash, v_offset + 2)::bigint << 8)
                | get_byte(v_hash, v_offset + 3)::bigint;
begin
  return lpad((v_bin % 1000000)::text, 6, '0');
end $$;

-- The matching time step, or null. Accepts one step of clock drift each way.
create or replace function public._totp_match(p_secret text, p_code text)
returns bigint
language plpgsql stable security definer set search_path = public, extensions as $$
declare
  v_key bytea := public._base32_decode(p_secret);
  v_code text := regexp_replace(coalesce(p_code, ''), '\D', '', 'g');
  v_now bigint := floor(extract(epoch from clock_timestamp()) / 30)::bigint;
begin
  if length(v_code) <> 6 then return null; end if;
  for i in -1 .. 1 loop
    if public._totp_at(v_key, v_now + i) = v_code then
      return v_now + i;
    end if;
  end loop;
  return null;
end $$;

create or replace function public._recovery_code()
returns text
language plpgsql volatile security definer set search_path = public, extensions as $$
declare
  v text := public._base32(gen_random_bytes(5));
begin
  return substr(v, 1, 4) || '-' || substr(v, 5, 4);
end $$;

revoke all on function public._base32(bytea) from public, anon, authenticated;
revoke all on function public._base32_decode(text) from public, anon, authenticated;
revoke all on function public._totp_at(bytea, bigint) from public, anon, authenticated;
revoke all on function public._totp_match(text, text) from public, anon, authenticated;
revoke all on function public._recovery_code() from public, anon, authenticated;

-- ---------- 4. status ----------
-- 0046 returned two columns; the panel also needs "verified in this window".
-- 0046 created this function with a different OUT shape, and Postgres refuses a
-- replace that changes the return type. Production carries the version below,
-- so the drop makes the file agree with what production already holds.
drop function if exists public.admin_2fa_status();

create or replace function public.admin_2fa_status()
returns table (enabled boolean, confirmed boolean, verified boolean)
language sql stable security definer set search_path = public as $$
  select
    coalesce(u.two_factor_enabled, false),
    (t.confirmed_at is not null),
    -- coalesce, not a bare comparison: with no factor `last_used_at` is null and
    -- a null column makes the panel's status line disappear instead of saying "no".
    coalesce(t.last_used_at > now() - interval '12 hours', false)
  from public.users u
  left join public.user_two_factor t on t.user_id = u.id
  where u.id = auth.uid() and public.is_admin_role()
$$;

revoke all on function public.admin_2fa_status() from public, anon;
grant execute on function public.admin_2fa_status() to authenticated;

-- ---------- 5. enrolment ----------
create or replace function public.admin_2fa_begin()
returns table (secret text, otpauth_uri text)
language plpgsql volatile security definer set search_path = public, extensions as $$
declare
  v_user uuid := auth.uid();
  v_secret text;
  v_email text;
begin
  if v_user is null or not public.is_admin_role() then
    raise exception 'not_admin' using errcode = '42501';
  end if;
  if exists (
    select 1 from public.user_two_factor t
     where t.user_id = v_user and t.confirmed_at is not null
  ) then
    raise exception 'two_factor_already_enabled' using errcode = 'P0001';
  end if;

  v_secret := public._base32(gen_random_bytes(20));
  insert into public.user_two_factor (user_id, secret, recovery_codes, confirmed_at)
  values (v_user, v_secret, '{}'::text[], null)
  on conflict (user_id) do update
    set secret = excluded.secret,
        recovery_codes = '{}'::text[],
        confirmed_at = null,
        failed_attempts = 0,
        locked_until = null,
        last_step = null,
        updated_at = now();

  select email into v_email from auth.users where id = v_user;
  return query select
    v_secret,
    'otpauth://totp/' || replace(replace(coalesce(v_email, 'admin'), '@', '%40'), ' ', '%20')
      || '?secret=' || v_secret
      || '&issuer=Tawsellni&algorithm=SHA1&digits=6&period=30';
end $$;

revoke all on function public.admin_2fa_begin() from public, anon;
grant execute on function public.admin_2fa_begin() to authenticated;

-- Verifies one code against a *confirmed* factor, updates the lockout counter
-- and consumes recovery codes. Internal: callers gate on the admin role.
create or replace function public._admin_2fa_check(p_user uuid, p_code text)
returns boolean
language plpgsql volatile security definer set search_path = public, extensions as $$
declare
  v_row public.user_two_factor;
  v_step bigint;
  v_hash text;
begin
  select * into v_row from public.user_two_factor where user_id = p_user for update;
  if not found or v_row.confirmed_at is null then return false; end if;
  if v_row.locked_until is not null and v_row.locked_until > now() then return false; end if;

  v_step := public._totp_match(v_row.secret, p_code);
  if v_step is not null then
    -- A code from the window already used must not be accepted twice.
    if v_step <= coalesce(v_row.last_step, 0) then return false; end if;
    update public.user_two_factor
       set last_used_at = now(), last_step = v_step,
           failed_attempts = 0, locked_until = null
     where user_id = p_user;
    return true;
  end if;

  v_hash := encode(digest(upper(replace(trim(coalesce(p_code, '')), '-', '')), 'sha256'), 'hex');
  if v_hash = any(v_row.recovery_codes) then
    update public.user_two_factor
       set recovery_codes = array_remove(recovery_codes, v_hash),
           last_used_at = now(), failed_attempts = 0, locked_until = null
     where user_id = p_user;
    return true;
  end if;

  update public.user_two_factor
     set failed_attempts = failed_attempts + 1,
         locked_until = case
           when failed_attempts + 1 >= 5 then now() + interval '15 minutes'
           else locked_until
         end
   where user_id = p_user;
  return false;
end $$;

revoke all on function public._admin_2fa_check(uuid, text) from public, anon, authenticated;

-- Confirms the pending secret and returns the plaintext recovery codes **once**.
create or replace function public.admin_2fa_confirm(p_code text)
returns text[]
language plpgsql volatile security definer set search_path = public, extensions as $$
declare
  v_user uuid := auth.uid();
  v_row public.user_two_factor;
  v_step bigint;
  v_codes text[] := '{}'::text[];
  v_code text;
begin
  if v_user is null or not public.is_admin_role() then
    raise exception 'not_admin' using errcode = '42501';
  end if;

  select * into v_row from public.user_two_factor where user_id = v_user for update;
  if not found then
    raise exception 'enrollment_not_started' using errcode = 'P0001';
  end if;
  if v_row.confirmed_at is not null then
    raise exception 'two_factor_already_enabled' using errcode = 'P0001';
  end if;
  if v_row.locked_until is not null and v_row.locked_until > now() then
    raise exception 'too_many_attempts' using errcode = 'P0001';
  end if;

  v_step := public._totp_match(v_row.secret, p_code);
  if v_step is null then
    update public.user_two_factor
       set failed_attempts = failed_attempts + 1,
           locked_until = case
             when failed_attempts + 1 >= 5 then now() + interval '15 minutes'
             else locked_until
           end
     where user_id = v_user;
    raise exception 'invalid_code' using errcode = 'P0001';
  end if;

  for i in 1 .. 10 loop
    v_code := public._recovery_code();
    v_codes := v_codes || v_code;
  end loop;

  update public.user_two_factor
     set confirmed_at = now(),
         last_used_at = now(),
         last_step = v_step,
         -- Hashed the same way `_admin_2fa_check` hashes input: uppercase, no
         -- separator. Hashing the printed form would make every code unusable.
         recovery_codes = (
           select array_agg(encode(digest(upper(replace(c, '-', '')), 'sha256'), 'hex'))
             from unnest(v_codes) as c
         ),
         failed_attempts = 0,
         locked_until = null
   where user_id = v_user;

  update public.users set two_factor_enabled = true where id = v_user;
  return v_codes;
end $$;

revoke all on function public.admin_2fa_confirm(text) from public, anon;
grant execute on function public.admin_2fa_confirm(text) to authenticated;

-- ---------- 6. verify / disable ----------
create or replace function public.admin_2fa_verify(p_code text)
returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare
  v_user uuid := auth.uid();
  v_ok boolean;
  v_row public.user_two_factor;
begin
  if v_user is null or not public.is_admin_role() then
    raise exception 'not_admin' using errcode = '42501';
  end if;

  v_ok := public._admin_2fa_check(v_user, p_code);
  select * into v_row from public.user_two_factor where user_id = v_user;
  return jsonb_build_object(
    'ok', v_ok,
    'locked_until', v_row.locked_until,
    'attempts_left', greatest(0, 5 - coalesce(v_row.failed_attempts, 0))
  );
end $$;

revoke all on function public.admin_2fa_verify(text) from public, anon;
grant execute on function public.admin_2fa_verify(text) to authenticated;

create or replace function public.admin_2fa_disable(p_code text)
returns boolean
language plpgsql volatile security definer set search_path = public as $$
declare
  v_user uuid := auth.uid();
begin
  if v_user is null or not public.is_admin_role() then
    raise exception 'not_admin' using errcode = '42501';
  end if;
  if not public._admin_2fa_check(v_user, p_code) then
    return false;
  end if;
  delete from public.user_two_factor where user_id = v_user;
  update public.users set two_factor_enabled = false where id = v_user;
  return true;
end $$;

revoke all on function public.admin_2fa_disable(text) from public, anon;
grant execute on function public.admin_2fa_disable(text) to authenticated;
