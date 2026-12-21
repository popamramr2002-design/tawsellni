-- 20261230_role_activation_notifications.sql
-- Shared identity documents (selfie, national ID) count for every role of the
-- same user. Approving one document can therefore complete several held roles
-- (rider, captain, guardian, artisan, delivery agent) at once.
--
-- Changes:
--   1. sync_role_activation() sends one in-app notification when a role moves
--      to approved (never on repeat calls), so the app knows the role opened.
--   2. review_document() syncs every role held by the document owner, not just
--      the document's own role, and stores a clear approved/rejected message
--      with status + role in the payload for live in-app notifications.
--   3. activate_role() syncs the role after inserting a pending row, so a role
--      whose required documents are already approved becomes approved directly.

create or replace function public.sync_role_activation(p_user uuid, p_role public.user_role)
returns boolean language plpgsql security definer set search_path = public as $$
declare
  v_suspended boolean;
  v_prev text;
  v_label text;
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

  select status::text into v_prev
    from public.user_roles
   where user_id = p_user and role = p_role;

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

  if v_prev is distinct from 'approved' then
    v_label := case p_role::text
      when 'rider' then 'الراكب'
      when 'captain' then 'الكابتن'
      when 'guardian' then 'ولي الأمر'
      when 'artisan' then 'الصنايعي'
      when 'delivery_agent' then 'المندوب'
      when 'admin' then 'الإدارة'
      else p_role::text
    end;
    insert into public.notifications (user_id, title, body, payload)
    values (p_user,
            'تم تفعيل دورك',
            'تم اعتماد مستنداتك وفتح دور ' || v_label || ' في حسابك.',
            jsonb_build_object('type', 'role_activated', 'role', p_role::text));
  end if;

  return true;
end $$;

create or replace function public.review_document(p_document uuid, p_status doc_status, p_reason text default null)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_doc public.documents;
  v_role public.user_role;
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
    for v_role in
      select distinct ur.role
        from public.user_roles ur
       where ur.user_id = v_doc.user_id
      union
      select u.role from public.users u where u.id = v_doc.user_id
      union
      select coalesce(v_doc.role, 'captain'::public.user_role)
    loop
      perform public.sync_role_activation(v_doc.user_id, v_role);
    end loop;
  end if;

  insert into public.notifications (user_id, title, body, payload)
  values (v_doc.user_id,
          case when p_status = 'approved' then 'تم اعتماد وثيقتك' else 'تم رفض وثيقتك' end,
          case when p_status = 'approved'
               then 'تمت مراجعة الوثيقة واعتمادها بنجاح.'
               else coalesce(nullif(trim(p_reason), ''), 'يمكنك إعادة رفع الوثيقة بعد تعديلها.')
          end,
          jsonb_build_object(
            'type', 'document_review',
            'document_id', p_document,
            'status', p_status::text,
            'role', coalesce(v_doc.role::text, 'captain')
          ));
end $$;

grant execute on function public.review_document(uuid, doc_status, text) to authenticated;

create or replace function public.activate_role(p_role public.user_role)
returns void language plpgsql security definer set search_path = public as $$
begin
  -- insert into user_roles if not exists
  insert into public.user_roles (user_id, role, active, status)
  values (auth.uid(), p_role, false, 'pending')
  on conflict (user_id, role) do nothing;

  -- create profile if needed
  if p_role = 'captain' then
    insert into public.captain_profiles (user_id) values (auth.uid())
    on conflict (user_id) do nothing;
  elsif p_role = 'artisan' then
    insert into public.artisan_profiles (user_id) values (auth.uid())
    on conflict (user_id) do nothing;
  elsif p_role = 'delivery_agent' then
    insert into public.delivery_agent_profiles (user_id) values (auth.uid())
    on conflict (user_id) do nothing;
  end if;

  -- create activation request if none pending
  if not exists (
    select 1 from public.role_activation_requests
    where user_id = auth.uid() and role = p_role and status = 'pending'
  ) then
    insert into public.role_activation_requests (user_id, role, status)
    values (auth.uid(), p_role, 'pending');
  end if;

  -- A role whose required documents (including shared ones approved under
  -- another role) are already complete becomes approved right away.
  perform public.sync_role_activation(auth.uid(), p_role);
end $$;

grant execute on function public.activate_role(public.user_role) to authenticated;

-- Backfill: any role that is complete but still pending becomes approved and
-- gets its activation notification once.
do $$
declare r record;
begin
  for r in
    select distinct ur.user_id, ur.role
      from public.user_roles ur
     where ur.status = 'pending'
  loop
    begin
      perform public.sync_role_activation(r.user_id, r.role);
    exception when others then null;
    end;
  end loop;
end $$;
