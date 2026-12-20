-- 20261229_captain_activation_gate.sql
-- A role must not stay "pending" after the admin has approved every required
-- document for it. When the last required document is approved, auto-approve
-- the role in user_roles and close its pending activation request so the app
-- can switch the user straight to the captain screen.
--
-- Shared identity documents (selfie, national ID) count for every role of the
-- same user, so a rider's approved ID is not requested again for the captain role.

create or replace function public.role_docs_complete(p_user uuid, p_role public.user_role)
returns boolean language sql stable security definer set search_path = public as $$
  select not exists (
    select 1
      from public.role_required_documents r
     where r.role = p_role
       and r.required
       and not exists (
         select 1
           from public.documents d
          where d.user_id = p_user
            and d.status = 'approved'
            and d.type = r.doc_kind
            and d.side = r.side
            and (
              d.role = p_role
              or r.doc_kind::text in ('selfie', 'national_id')
            )
       )
  );
$$;

create or replace function public.sync_role_activation(p_user uuid, p_role public.user_role)
returns boolean language plpgsql security definer set search_path = public as $$
declare
  v_suspended boolean;
begin
  if not public.role_docs_complete(p_user, p_role) then
    return false;
  end if;

  select exists (
    select 1 from public.user_roles
     where user_id = p_user and role = p_role and status = 'suspended'
  ) into v_suspended;
  if v_suspended then
    return false;
  end if;

  insert into public.user_roles (user_id, role, active, status)
  values (p_user, p_role, false, 'approved')
  on conflict (user_id, role) do update
    set status = 'approved',
        updated_at = now();

  update public.role_activation_requests
     set status = 'approved',
         reviewed_at = coalesce(reviewed_at, now()),
         updated_at = now()
   where user_id = p_user and role = p_role and status = 'pending';

  return true;
end $$;

-- Keep review_document as the single admin entry point, and sync the role
-- right after every document decision.
create or replace function public.review_document(p_document uuid, p_status doc_status, p_reason text default null)
returns void language plpgsql security definer set search_path = public as $$
declare v_doc public.documents;
begin
  if not public.is_admin() then raise exception 'NOT_ADMIN'; end if;
  select * into v_doc from public.documents where id = p_document for update;
  if v_doc.id is null then raise exception 'DOC_NOT_FOUND'; end if;
  update public.documents
     set status = p_status,
         reject_reason = p_reason,
         reviewed_by = auth.uid(),
         reviewed_at = now()
   where id = p_document;
  perform public.refresh_docs_verified(v_doc.user_id);
  if p_status = 'approved' then
    perform public.sync_role_activation(v_doc.user_id, coalesce(v_doc.role, 'captain'::public.user_role));
  end if;

  insert into public.notifications (user_id, title, body, payload)
  values (v_doc.user_id,
          case when p_status = 'approved' then 'تم اعتماد وثيقتك' else 'تم رفض وثيقتك' end,
          coalesce(p_reason, 'يمكنك الآن استقبال الطلبات'),
          jsonb_build_object('type', 'document_review', 'document_id', p_document));
end $$;

grant execute on function public.review_document(uuid, doc_status, text) to authenticated;

-- Backfill existing accounts: any held role whose required documents are all
-- approved becomes approved now (suspended roles are left untouched).
do $$
declare r record;
begin
  for r in
    select distinct ur.user_id, ur.role from public.user_roles ur
    union
    select u.id, u.role from public.users u
  loop
    begin
      perform public.sync_role_activation(r.user_id, r.role);
    exception when others then null;
    end;
  end loop;
end $$;
