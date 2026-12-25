-- ═══════════════════════════════════════════════════════════════════════════
-- 20270184_add_class_document.sql — adding one paper must not delete six
-- ═══════════════════════════════════════════════════════════════════════════
-- The reading rule from 20270182 is «a class with its own rows uses them instead
-- of the role's rows». That rule has a trap in a panel: the owner opens
-- «أتوبيس», which has no papers of its own and shows the six general ones, taps
-- «ضيف ورقة» for a police record, and the class now has exactly one paper. Six
-- quietly disappear.
--
-- So adding a paper is a server-side step, not a bare insert: if the class has
-- nothing of its own yet, copy the role's set into it first, then add the new
-- one. One function, one transaction, and the panel cannot get the order wrong.
--
-- It refuses three things instead of guessing: a caller who is not the admin, a
-- class that does not exist, and a paper the class already has.
begin;

create or replace function public.add_class_document(
  p_role text,
  p_class text,
  p_doc_kind text,
  p_side text,
  p_required boolean default true
) returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_role public.user_role;
  v_kind public.doc_kind;
  v_side public.doc_side;
  v_copied int := 0;
  v_order int;
  v_rows int;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'not_admin', 'message', 'مش من صلاحيتك');
  end if;

  begin
    v_role := p_role::public.user_role;
  exception when others then
    return jsonb_build_object('ok', false, 'error', 'bad_role', 'message', 'الدور مش معروف');
  end;

  if p_class is null or p_class = '' then
    return jsonb_build_object('ok', false, 'error', 'no_class', 'message', 'اختار الفئة الأول');
  end if;

  if not exists (select 1 from public.vehicle_types where key = p_class) then
    return jsonb_build_object('ok', false, 'error', 'unknown_class', 'message', 'الفئة دي مش موجودة');
  end if;

  if p_doc_kind is null or p_doc_kind = '' or p_side is null or p_side = '' then
    return jsonb_build_object('ok', false, 'error', 'no_document', 'message', 'اختار الورقة والوش');
  end if;

  begin
    v_kind := p_doc_kind::public.doc_kind;
    v_side := p_side::public.doc_side;
  exception when others then
    return jsonb_build_object('ok', false, 'error', 'bad_document', 'message', 'الورقة أو الوش مش معروفين');
  end;

  -- A class with nothing of its own is still showing the role's set. Give it
  -- that set explicitly before adding, so the owner sees six papers plus his
  -- new one rather than a class that suddenly asks for one.
  if not exists (
    select 1 from public.role_required_documents
     where role = v_role and vehicle_class = p_class
  ) then
    insert into public.role_required_documents
      (role, vehicle_class, doc_kind, side, required, sort_order)
    select role, p_class, doc_kind, side, required, sort_order
      from public.role_required_documents
     where role = v_role and vehicle_class is null
     order by sort_order;
    get diagnostics v_copied = row_count;
  end if;

  if exists (
    select 1 from public.role_required_documents
     where role = v_role and vehicle_class = p_class
       and doc_kind = v_kind and side = v_side
  ) then
    return jsonb_build_object('ok', false, 'error', 'already_there',
      'message', 'الورقة دي مطلوبة من الفئة بالفعل', 'copied', v_copied);
  end if;

  select coalesce(max(sort_order), 0) + 1 into v_order
    from public.role_required_documents
   where role = v_role and vehicle_class = p_class;

  insert into public.role_required_documents
    (role, vehicle_class, doc_kind, side, required, sort_order)
  values (v_role, p_class, v_kind, v_side, coalesce(p_required, true), v_order);

  select count(*) into v_rows
    from public.role_required_documents
   where role = v_role and vehicle_class = p_class;

  return jsonb_build_object('ok', true, 'copied', v_copied, 'rows', v_rows);
end;
$function$;

revoke all on function public.add_class_document(text, text, text, text, boolean) from public;
grant execute on function public.add_class_document(text, text, text, text, boolean) to authenticated;

commit;
