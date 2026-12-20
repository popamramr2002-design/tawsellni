-- 0069_fix_document_review_rpc.sql
-- Fix admin document review after multi_role_support renamed documents.captain_id → user_id.
-- The old functions still referenced the removed column, causing "record v.doc has no field captain id".

create or replace function public.refresh_docs_verified(p_captain uuid) returns boolean
language plpgsql security definer set search_path = public as $$
declare
  v_missing int;
  v_bool boolean;
begin
  select count(*) into v_missing from (
    values ('selfie'), ('national_id'), ('driving_license'), ('vehicle_license'), ('vehicle_photo')
  ) as req(type)
  where not exists (
    select 1 from public.documents d
     where d.user_id = p_captain and d.type::text = req.type and d.status = 'approved'
  );
  v_bool := v_missing = 0;
  update public.captain_profiles
     set docs_verified = v_bool,
         active = case when v_bool then active else false end
   where user_id = p_captain;
  return v_bool;
end $$;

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

  insert into public.notifications (user_id, title, body, payload)
  values (v_doc.user_id,
          case when p_status = 'approved' then 'تم اعتماد وثيقتك' else 'تم رفض وثيقتك' end,
          coalesce(p_reason, 'يمكنك الآن استقبال الطلبات'),
          jsonb_build_object('type', 'document_review', 'document_id', p_document));
end $$;

grant execute on function public.review_document(uuid, doc_status, text) to authenticated;
grant execute on function public.refresh_docs_verified(uuid) to authenticated;
