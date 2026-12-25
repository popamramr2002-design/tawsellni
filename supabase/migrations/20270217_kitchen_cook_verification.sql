-- ═══════════════════════════════════════════════════════════════════════════
-- 20270205_kitchen_cook_verification.sql — a cook could open a kitchen with no
-- verification at all
-- ═══════════════════════════════════════════════════════════════════════════
-- The finding: `cook_apply_screen.dart` collected a name, a WhatsApp number, an
-- area, a street, a map pin and dishes, and nothing else. `kitchen_applications`
-- had no document columns, and `role_required_documents` seeded rows for the
-- captain, the artisan, the delivery agent and the guardian but not for a cook.
-- So anyone could open a kitchen on the platform unverified.
--
-- What a home cook is asked for, and nothing more — she is cooking in her own
-- kitchen, not opening a restaurant:
--
--   * **national ID, front and back** — required, blocks the application;
--   * **a food-safety declaration** — required, and it is a checkbox whose exact
--     words are stored with the moment she accepted them, because a tick with no
--     text beside it proves nothing a year later;
--   * **a health certificate** — asked for, but it does NOT block her. Egypt
--     requires one of anyone handling food (valid two years) and a home cook
--     often does not have one yet; refusing her at the door would empty the
--     supply side of the whole service. She gets a deadline instead, recorded as
--     data, and the decision to enforce it is the owner's.
--
-- Not asked of a home cook, deliberately: commercial register, tax card, premises
-- licence. Consumer Protection Law 181/2018 art. 37 asks for those «إن وُجدا», so
-- a home cook with none is not in breach. Those belong to the restaurant side.
--
-- Verification: parsed with libpg_query and terminated. No database is touched.
-- ═══════════════════════════════════════════════════════════════════════════

-- ── 0. The upsert below needs a unique target ──────────────────────────────
-- `on conflict (role, doc_kind, side)` requires a unique constraint on exactly
-- those columns. `20261225` created the table with that primary key, but
-- production's table does not carry it — the replay found that before this file
-- could reach main, which is what a replay is for. It is added here, once, with
-- duplicates removed first so the constraint can be built on a table that already
-- has rows. If a unique constraint on those columns already exists, PostgreSQL
-- refuses the second one and the refusal is caught: the target is what matters,
-- not this name.
do $$
begin
  delete from public.role_required_documents a
   using public.role_required_documents b
   where a.ctid < b.ctid
     and a.role = b.role
     and a.doc_kind = b.doc_kind
     and a.side = b.side;

  begin
    alter table public.role_required_documents
      add constraint role_required_documents_role_doc_kind_side_key
      unique (role, doc_kind, side);
  exception
    when duplicate_object or duplicate_table or invalid_table_definition then
      null;
  end;
end $$;

-- ── 1. The documents a cook must give ──────────────────────────────────────
-- `national_id` already exists in the `doc_kind` enum, so this seed is safe in
-- one transaction. The health certificate needs a new enum value, and PostgreSQL
-- refuses to use a value added in the same transaction — it is 20270206, on its
-- own, the way 20270109 and 20270110 already work in this repository.

insert into public.role_required_documents (role, doc_kind, side, required, sort_order)
values
  ('cook', 'national_id', 'front', true, 1),
  ('cook', 'national_id', 'back',  true, 2)
on conflict (role, doc_kind, side) do update
  set required = excluded.required,
      sort_order = excluded.sort_order;

-- ── 2. The declaration, with its words ─────────────────────────────────────
-- A separate table rather than a boolean: the text she agreed to, the version of
-- it, and when. A `terms_accepted = true` column cannot answer «what did she
-- agree to?» two years later, and this one can.

create table if not exists public.kitchen_application_declarations (
  id             uuid primary key default gen_random_uuid(),
  application_id uuid not null references public.kitchen_applications(id) on delete cascade,
  version        text not null,
  text_ar        text not null,
  accepted_at    timestamptz not null default now(),
  accepted_by    uuid references public.users(id) on delete set null,
  unique (application_id, version)
);

alter table public.kitchen_application_declarations enable row level security;

drop policy if exists "a cook reads her own declaration" on public.kitchen_application_declarations;
create policy "a cook reads her own declaration" on public.kitchen_application_declarations
  for select to authenticated
  using (
    public.is_admin()
    or exists (
      select 1
        from public.kitchen_applications a
       where a.id = kitchen_application_declarations.application_id
         and right(regexp_replace(coalesce(a.phone, ''), '[^0-9]', '', 'g'), 9)
             = right(regexp_replace(coalesce((select u.phone from public.users u where u.id = auth.uid()), ''), '[^0-9]', '', 'g'), 9)
    )
  );

-- The words, in one place, so the text stored on a row and the text shown on the
-- screen cannot drift apart.
create or replace function public.kitchen_declaration_text(p_version text)
returns text
language sql
immutable
as $$
  select case p_version
    when '2026-12' then
      'أقرّ إني بطبخ في مطبخ بيتي، وبالتزم بنظافة المكان والمواد، وبإني مسؤولة عن '
      'سلامة الأكل اللي بيخرج من مطبخي، وبإني هبلّغ عن أي حالة تسمم أو شكوى فورًا. '
      'وبوافق إن المنصة تقدر توقف مطبخي لو ثبت إن فيه خطر على العميل.'
    else null
  end;
$$;

revoke all on function public.kitchen_declaration_text(text) from public, anon;
grant execute on function public.kitchen_declaration_text(text) to authenticated, anon;

-- ── 3. Recording it, by the woman herself ──────────────────────────────────
-- The caller supplies only the application and the version. The phone match is
-- against her own `users` row, the same rule `my_kitchen_status()` uses, so she
-- cannot record a declaration on someone else's application.

create or replace function public.record_kitchen_declaration(
  p_application_id uuid,
  p_version        text default '2026-12'
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_uid  uuid := auth.uid();
  v_app  public.kitchen_applications%rowtype;
  v_key  text;
  v_text text := public.kitchen_declaration_text(p_version);
begin
  if v_uid is null then
    return jsonb_build_object('error', 'not_signed_in');
  end if;
  if v_text is null then
    return jsonb_build_object('error', 'unknown_declaration_version');
  end if;

  select * into v_app from public.kitchen_applications where id = p_application_id;
  if not found then
    return jsonb_build_object('error', 'application_not_found');
  end if;

  select right(regexp_replace(coalesce(u.phone, ''), '[^0-9]', '', 'g'), 9)
    into v_key
    from public.users u
   where u.id = v_uid
     and u.deleted_at is null;

  if v_key is null
     or v_key <> right(regexp_replace(coalesce(v_app.phone, ''), '[^0-9]', '', 'g'), 9) then
    return jsonb_build_object('error', 'unauthorized');
  end if;

  insert into public.kitchen_application_declarations
    (application_id, version, text_ar, accepted_by)
  values (p_application_id, p_version, v_text, v_uid)
  on conflict (application_id, version) do nothing;

  return jsonb_build_object(
    'application_id', p_application_id,
    'version', p_version,
    'accepted_at', (
      select d.accepted_at
        from public.kitchen_application_declarations d
       where d.application_id = p_application_id and d.version = p_version
    )
  );
end $$;

revoke all on function public.record_kitchen_declaration(uuid, text) from public, anon;
grant execute on function public.record_kitchen_declaration(uuid, text) to authenticated;

-- ── 4. The health certificate: a deadline, not a door ──────────────────────
-- Recorded as data and readable, so the operator can see who is late without the
-- app refusing anyone at signup. Whether an overdue certificate stops a kitchen
-- from taking orders is the owner's decision; nothing here enforces it.

alter table public.kitchen_applications
  add column if not exists health_certificate_due_at timestamptz;

create or replace function public.kitchen_health_certificate(p_kitchen_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_app public.kitchen_applications%rowtype;
begin
  select a.* into v_app
    from public.kitchen_applications a
    join public.kitchens k on k.application_id = a.id
   where k.id = p_kitchen_id
   limit 1;

  if not found then
    return jsonb_build_object('required', false, 'reason', 'no_application');
  end if;

  return jsonb_build_object(
    'required', v_app.health_certificate_due_at is not null,
    'due_at', v_app.health_certificate_due_at,
    'overdue', v_app.health_certificate_due_at is not null
               and v_app.health_certificate_due_at < now()
  );
end $$;

revoke all on function public.kitchen_health_certificate(uuid) from public, anon;
grant execute on function public.kitchen_health_certificate(uuid) to authenticated;
