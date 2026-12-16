-- Gender verification for riders and captains (prepared, not applied yet).
--
-- * Every account picks its gender and uploads the national ID front/back
--   (and an optional selfie) on the sign-up flow.
-- * An admin reviews the request in /verifications.
-- * On approval: users.gender = confirmed gender, users.gender_verified = true,
--   and for captains captain_profiles.is_female_verified mirrors the result.
-- * `eligible_captains_for_ride()` and `captain_accept_request()` (0032/0043)
--   already enforce «سائقات فقط» using `is_female_verified`.
--
-- Safe to re-run.

alter table public.users add column if not exists gender_verified boolean not null default false;
alter table public.users add column if not exists gender_verified_at timestamptz;

create table if not exists public.gender_verifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null unique references public.users(id) on delete cascade,
  role text not null default 'rider' check (role in ('rider', 'captain')),
  declared_gender text not null check (declared_gender in ('male', 'female')),
  id_front_path text,
  id_back_path text,
  selfie_path text,
  status public.doc_status not null default 'pending',
  reject_reason text,
  reviewed_by uuid references public.users(id) on delete set null,
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists gender_verifications_status_idx
  on public.gender_verifications (status, created_at desc);

drop trigger if exists gender_verifications_updated_at on public.gender_verifications;
create trigger gender_verifications_updated_at
  before update on public.gender_verifications
  for each row execute function set_updated_at();

alter table public.gender_verifications enable row level security;

drop policy if exists "owner reads own gender verification" on public.gender_verifications;
create policy "owner reads own gender verification" on public.gender_verifications
  for select to authenticated
  using (user_id = auth.uid() or is_admin());

drop policy if exists "admins manage gender verifications" on public.gender_verifications;
create policy "admins manage gender verifications" on public.gender_verifications
  for all to authenticated
  using (is_admin()) with check (is_admin());

-- Non-admins may not approve themselves: only review fields are guarded, the
-- submit RPC bypasses this with a transaction-local flag.
create or replace function public.guard_gender_verification()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if current_setting('app.gender_verification_submit', true) = 'on' then
    return new;
  end if;
  if not is_admin() then
    if new.status is distinct from old.status
       or new.reviewed_by is distinct from old.reviewed_by
       or new.reviewed_at is distinct from old.reviewed_at
       or new.reject_reason is distinct from old.reject_reason
       or new.declared_gender is distinct from old.declared_gender then
      raise exception 'NOT_ADMIN';
    end if;
  end if;
  return new;
end $$;

drop trigger if exists gender_verifications_guard on public.gender_verifications;
create trigger gender_verifications_guard
  before update on public.gender_verifications
  for each row execute function public.guard_gender_verification();

-- ---------- submit (the signed-in user) ----------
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

-- ---------- review (admin only) ----------
create or replace function public.review_gender_verification(
  p_verification uuid,
  p_status public.doc_status,
  p_reason text default null,
  p_verified_gender text default null
) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_row public.gender_verifications;
  v_gender text;
begin
  if not is_admin() then raise exception 'NOT_ADMIN'; end if;

  select * into v_row
    from public.gender_verifications
   where id = p_verification
   for update;
  if v_row.id is null then raise exception 'VERIFICATION_NOT_FOUND'; end if;

  if p_verified_gender is not null and p_verified_gender not in ('male', 'female') then
    raise exception 'INVALID_GENDER';
  end if;

  update public.gender_verifications
     set status = p_status,
         reject_reason = case when p_status = 'rejected' then p_reason else null end,
         reviewed_by = auth.uid(),
         reviewed_at = now(),
         updated_at = now()
   where id = p_verification;

  if p_status = 'approved' then
    v_gender := coalesce(p_verified_gender, v_row.declared_gender);
    update public.users
       set gender = v_gender,
           gender_verified = true,
           gender_verified_at = now(),
           updated_at = now()
     where id = v_row.user_id;
    update public.captain_profiles
       set is_female_verified = (v_gender = 'female'),
           female_verification_doc_url = coalesce(v_row.id_front_path, female_verification_doc_url)
     where user_id = v_row.user_id;
  else
    update public.users
       set gender_verified = false,
           gender_verified_at = null,
           updated_at = now()
     where id = v_row.user_id;
    update public.captain_profiles
       set is_female_verified = false
     where user_id = v_row.user_id;
  end if;

  insert into public.notifications (user_id, title, body, payload)
  values (
    v_row.user_id,
    case when p_status = 'approved' then 'تم توثيق الجنس' else 'تم رفض توثيق الجنس' end,
    case when p_status = 'approved' then 'يمكنك الآن استخدام مزايا الأمان المخصصة.'
         else coalesce(p_reason, 'أعد رفع صورة البطاقة بوضوح.') end,
    jsonb_build_object('type', 'gender_verification', 'status', p_status)
  );
end $$;

grant execute on function public.review_gender_verification(uuid, public.doc_status, text, text) to authenticated;
