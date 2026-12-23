-- 20270158_captain_profile_insert_guard.sql
-- A signed-in user could make himself a verified captain in one insert.
--
-- The guard that exists, guard_verification_flags, is attached to UPDATE only,
-- and it compares new against old. On an insert `old` is null, so that
-- comparison would refuse every insert rather than the dishonest ones — which
-- is why it was never attached to insert at all, and why the hole stayed open.
--
-- This trigger refuses the flags on INSERT and nothing else:
--   * docs_verified, is_female_verified or active true from a non-admin -> refused
--   * the same row with those flags false -> allowed, because a captain still
--     has to be able to create her own profile before an operator reviews her
--
-- It refuses the flags, not the row. The UPDATE path keeps using
-- guard_verification_flags, which already covers it.

create or replace function public.guard_captain_profile_insert()
returns trigger
language plpgsql
set search_path to 'public', 'pg_temp'
as $$
-- Deliberately NOT security definer: under definer rights current_user becomes
-- the function's owner, so the check below would see 'postgres' and allow every
-- insert. That is exactly how this trigger failed on its first test.
begin
  -- Server-side work (service role, migrations, admin RPCs) is not the threat
  -- this guards; a client is.
  if current_user not in ('authenticated', 'anon') then
    return new;
  end if;
  if public.is_admin() then
    return new;
  end if;
  if coalesce(new.docs_verified, false)
     or coalesce(new.is_female_verified, false)
     or coalesce(new.active, false) then
    raise exception 'VERIFICATION_FIELDS_READ_ONLY'
      using hint = 'حالة التوثيق تُراجع من الإدارة، ولا يمكن تعديلها من التطبيق.';
  end if;
  return new;
end $$;

drop trigger if exists captain_profiles_verification_insert_guard on public.captain_profiles;
create trigger captain_profiles_verification_insert_guard
  before insert on public.captain_profiles
  for each row execute function public.guard_captain_profile_insert();
