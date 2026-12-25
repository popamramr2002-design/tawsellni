-- ═══════════════════════════════════════════════════════════════════════════
-- Recording the declaration a cook accepted
-- ═══════════════════════════════════════════════════════════════════════════
-- `kitchen_application_declarations` has stored the version, the words and the
-- moment since 20270217, and until now nothing ever wrote to it: the table was
-- there and no screen could fill it.
--
-- The function writes the words the server holds for `p_version`, never words the
-- app sends. A client that could send its own text could accept a text nobody
-- approved, and the row would still look like an agreement.
--
-- The ownership check is the same rule the read policy uses — the phone on the
-- application matches the signed-in user's phone, last nine digits — because a
-- declaration on someone else's application is a record that means nothing.
--
-- Unnumbered on purpose: the publish agent's allocator owns the number.
-- ═══════════════════════════════════════════════════════════════════════════

create or replace function public.record_kitchen_declaration(
  p_application_id uuid,
  p_version        text
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_text  text;
  v_owner boolean;
begin
  select public.kitchen_declaration_text(p_version) into v_text;
  if v_text is null then
    raise exception 'unknown_declaration_version';
  end if;

  select exists (
    select 1
      from public.kitchen_applications a
     where a.id = p_application_id
       and right(regexp_replace(coalesce(a.phone, ''), '[^0-9]', '', 'g'), 9)
           = right(regexp_replace(coalesce(
               (select u.phone from public.users u where u.id = auth.uid()),
               ''), '[^0-9]', '', 'g'), 9)
  ) into v_owner;

  if not v_owner then
    raise exception 'not_your_application';
  end if;

  insert into public.kitchen_application_declarations
    (application_id, version, text_ar, accepted_by)
  values
    (p_application_id, p_version, v_text, auth.uid())
  on conflict (application_id, version) do nothing;
end $$;

revoke all on function public.record_kitchen_declaration(uuid, text) from public, anon;
grant execute on function public.record_kitchen_declaration(uuid, text) to authenticated;
