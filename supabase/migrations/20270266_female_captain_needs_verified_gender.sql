-- female_captain_needs_verified_gender.sql
-- (unnumbered on purpose: the database agent assigns the migration number)
--
-- Two rules the gender verification needs, both from the same day's words:
--
--   1. «سائقات فقط» is a request only a verified woman may make.
--      «لما راكب يطلب كابتن انثى ويفعل الخيار من شاشة الاعدادات وهو مش موثق انة
--       انثى تظهر لة رسالة بأنه يجب توثيق النوع كأنثى»
--      The screen refuses to move the switch and shows the message with the
--      upload (lib/features/safety/widgets/female_captain_gate.dart). A screen is
--      not a rule: the column is writable by any client holding the user's token,
--      and the matching functions read it straight from this row.
--
--   2. The verification itself asks for a selfie, and the RPC has to say so.
--      The screen requires it since 2026-12-25, but an older build can still call
--      the RPC with p_selfie = null, and a gender verification with no face is the
--      one that proves least.
--
-- Safe to re-run: `create or replace` and a dropped-and-recreated trigger.

begin;

-- ── 1. the switch needs a verified female ──────────────────────────────────
create or replace function public.guard_female_driver_preference()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_verified boolean;
begin
  if not coalesce(new.female_driver_only, false) then
    return new;
  end if;

  -- Already on: this write is about another switch or the contacts. A row that
  -- was on before this rule existed must not lock its owner out of the rest of
  -- her safety settings.
  if tg_op = 'UPDATE' and coalesce(old.female_driver_only, false) then
    return new;
  end if;

  select (u.gender = 'female' and coalesce(u.gender_verified, false))
    into v_verified
    from public.users u
   where u.id = new.user_id;

  if coalesce(v_verified, false) then
    return new;
  end if;

  raise exception 'GENDER_NOT_VERIFIED'
    using hint = 'لازم نوثّق النوع كأنثى الأول، وبعد الموافقة الخيار يتفتح لوحده.',
          detail = 'FEMALE_CAPTAIN_NEEDS_VERIFIED_GENDER';
end $$;

comment on function public.guard_female_driver_preference() is
  'Refuses female_driver_only = true unless users.gender is female and users.gender_verified is true. Turning it on is a request only a verified woman can make; every other write to the row is untouched.';

drop trigger if exists user_safety_settings_female_gate on public.user_safety_settings;
create trigger user_safety_settings_female_gate
  before insert or update on public.user_safety_settings
  for each row execute function public.guard_female_driver_preference();

-- ── 2. the selfie is part of the verification ──────────────────────────────
-- Same function as 20261215_gender_verification.sql, with one added guard after
-- the ID check. Everything else is copied unchanged on purpose: this replaces the
-- body, so anything left out here is a behaviour removed.
create or replace function public.submit_gender_verification(
  p_gender text,
  p_id_front text,
  p_id_back text default null,
  p_selfie text default null
) returns public.gender_verifications
language plpgsql security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid();
  v_role text;
  v_row public.gender_verifications;
begin
  if v_uid is null then raise exception 'UNAUTHENTICATED'; end if;
  if p_gender not in ('male', 'female') then raise exception 'INVALID_GENDER'; end if;
  if coalesce(trim(p_id_front), '') = '' then raise exception 'ID_REQUIRED'; end if;
  -- New: the face photo is required, not optional (2026-12-25).
  if coalesce(trim(p_selfie), '') = '' then raise exception 'SELFIE_REQUIRED'; end if;

  select case when role = 'captain' then 'captain' else 'rider' end
    into v_role
    from public.users
   where id = v_uid;

  perform set_config('app.gender_verification_submit', 'on', true);

  update public.users
     set gender = p_gender,
         gender_verified = false,
         gender_verified_at = null,
         updated_at = now()
   where id = v_uid;

  insert into public.gender_verifications (
    user_id, role, declared_gender, id_front_path, id_back_path, selfie_path,
    status, reject_reason, reviewed_by, reviewed_at
  ) values (
    v_uid, coalesce(v_role, 'rider'), p_gender, p_id_front, p_id_back, p_selfie,
    'pending', null, null, null
  )
  on conflict (user_id) do update
    set role = excluded.role,
        declared_gender = excluded.declared_gender,
        id_front_path = excluded.id_front_path,
        id_back_path = excluded.id_back_path,
        selfie_path = excluded.selfie_path,
        status = 'pending',
        reject_reason = null,
        reviewed_by = null,
        reviewed_at = null,
        updated_at = now()
  returning * into v_row;

  update public.captain_profiles
     set is_female_verified = false,
         female_verification_doc_url = p_id_front
   where user_id = v_uid;

  insert into public.notifications (user_id, title, body, payload)
  values (
    v_uid,
    'تم إرسال طلب توثيق الجنس',
    'طلبك قيد المراجعة، وسيصلك إشعار بالنتيجة.',
    jsonb_build_object('type', 'gender_verification', 'status', 'pending')
  );

  return v_row;
end $$;

grant execute on function public.submit_gender_verification(text, text, text, text) to authenticated;

commit;
