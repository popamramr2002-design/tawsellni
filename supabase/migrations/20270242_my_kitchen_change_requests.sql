-- 20270242_my_kitchen_change_requests.sql
--
-- The cook's settings screen asks for her own change requests through
-- `my_kitchen_change_requests`. The function was never written: production has
-- `kitchen_change_requests` plus `submit_`, `approve_`, `reject_` and
-- `withdraw_kitchen_change`, and no reader. The client's error path throws
-- rather than degrading (supabase_kitchen_repository.dart:792), so
-- cook_settings_screen.dart:175 showed a failure and a retry button to her
-- every time she opened her settings.
--
-- It takes no kitchen id, on purpose. A parameter naming the kitchen would let
-- any signed-in account read another cook's submissions, her admin notes and
-- her payloads. The caller comes from auth.uid(), and the rows are the ones she
-- submitted herself. Do not "improve" this by adding p_kitchen_id back.
--
-- The column names are the keys `KitchenChangeRequest.fromMap` already reads:
-- id, kitchen_id, status, payload, admin_note, submitted_at (created_at),
-- reviewed_at. Do not tidy them to something nicer.
--
-- Same shape as the rest of the family: SECURITY DEFINER with search_path
-- pinned, execute for authenticated only, nothing for anon.

create or replace function public.my_kitchen_change_requests()
returns table (
  id uuid,
  kitchen_id uuid,
  status text,
  payload jsonb,
  admin_note text,
  submitted_at timestamptz,
  reviewed_at timestamptz
)
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $function$
  select c.id,
         c.kitchen_id,
         c.status,
         c.payload,
         c.admin_note,
         c.created_at,
         c.reviewed_at
    from public.kitchen_change_requests c
   where c.submitted_by = auth.uid()
   order by c.created_at desc;
$function$;

revoke all on function public.my_kitchen_change_requests() from public;
revoke all on function public.my_kitchen_change_requests() from anon;
grant execute on function public.my_kitchen_change_requests() to authenticated;
