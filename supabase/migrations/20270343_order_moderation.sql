-- 20270343_order_moderation.sql
--
-- His words, 26 Dec 12:34: «بس الادمن لازم يتابع الطلبات اللى بتنزل فى اللوحة
-- علشان لو فى طلبات مش كويسة أو كلام مسيئ ومن حق الادمن يرفض الطلب او يلغية
-- أو يرسل للتعديل».
--
-- The panel could already cancel an order, with a reason typed into a dialog,
-- and that reason went into the row's own `cancel_reason`. What it could not do
-- is the other two moves, and it kept no record of who decided what and why.
--
-- So this adds the smallest thing that makes the three moves real:
--
--   * a status for «مرجع للتعديل» on the four kinds that can be edited — a
--     request, a shipment, a kitchen order, a grocery order. A school invoice is
--     a bill, not something a customer edits, so it takes reject and cancel and
--     refuses send-back in words;
--   * one table that records every moderation move: which order, which action,
--     the reason in the admin's own words, who he blamed, which admin, and the
--     status it had before, so a resumed order goes back where it was;
--   * the two numbers the panel must not hardcode: how short a reason may be,
--     and the words that mark an order as abusive in the list.
--
-- Nothing here decides what a cancelled order is. `cancelled` stays the one
-- answer for that, and the money and the notifications stay in the functions
-- that already own them (`admin_cancel_request`, `admin_stop_kitchen_order`);
-- the function in 20270344 calls them rather than repeating them.

-- ── 1. «مرجع للتعديل» as a status of its own ────────────────────────────────
alter type public.request_status add value if not exists 'returned';

alter table public.kitchen_orders drop constraint if exists kitchen_orders_status_check;
alter table public.kitchen_orders add constraint kitchen_orders_status_check
  check (status = any (array[
    'pending', 'accepted', 'preparing', 'dispatching', 'dispatch_stalled',
    'on_the_way', 'delivered', 'cancelled', 'rejected', 'closed', 'returned'
  ]));

alter table public.grocery_orders drop constraint if exists grocery_orders_status_check;
alter table public.grocery_orders add constraint grocery_orders_status_check
  check (status = any (array['pending', 'confirmed', 'preparing', 'on_the_way', 'delivered', 'cancelled', 'returned']));

alter table public.shipments drop constraint if exists shipments_status_check;
alter table public.shipments add constraint shipments_status_check
  check (status = any (array[
    'pending', 'assigned', 'picked_up', 'in_transit', 'out_for_delivery',
    'returning', 'delivered', 'cancelled', 'returned'
  ]));

-- ── 2. One record per move, with the reason and who carried it ──────────────
create table if not exists public.order_moderation_actions (
  id uuid primary key default gen_random_uuid(),
  order_kind text not null check (order_kind in ('ride', 'shipment', 'kitchen', 'grocery', 'school')),
  order_id uuid not null,
  action text not null check (action in ('reject', 'cancel', 'send_back')),
  reason text not null check (length(btrim(reason)) >= 4),
  blamed_party text not null default 'none' check (blamed_party in ('customer', 'captain', 'kitchen', 'none')),
  previous_status text,
  status_after text,
  admin_id uuid not null default auth.uid(),
  created_at timestamptz not null default now()
);

create index if not exists order_moderation_actions_order_idx
  on public.order_moderation_actions (order_kind, order_id, created_at desc);

comment on table public.order_moderation_actions is
  'Every admin moderation move on an order: the reason in his words, who he blamed, and the status before it, so a returned order can resume where it was.';
comment on column public.order_moderation_actions.blamed_party is
  'Who carries the fault: the customer, the captain, the kitchen, or none when the platform carries it.';

alter table public.order_moderation_actions enable row level security;

drop policy if exists "admin reads order moderation" on public.order_moderation_actions;
create policy "admin reads order moderation" on public.order_moderation_actions
  for select using (public.is_admin());

drop policy if exists "admin writes order moderation" on public.order_moderation_actions;
create policy "admin writes order moderation" on public.order_moderation_actions
  for insert with check (public.is_admin());

-- ── 3. The two numbers the panel reads instead of writing down ───────────────
insert into public.app_settings (key, value, value_type, category, label_ar, description_ar, is_public)
values
  ('order_moderation_reason_min_chars', '4'::jsonb, 'number', 'orders', 'أقل طول للسبب',
   'أقل عدد حروف مقبول في سبب الرفض أو الإلغاء أو الإرجاع للتعديل. السبب بيوصل للعميل، فمينفعش يكون كلمة واحدة.', false),
  ('order_abuse_words', '["كلب","حمار","غبي","تافه","حقير","قذر","عبيط","اهبل","زفت","خرا","بضان"]'::jsonb, 'json', 'orders', 'كلمات مسيئة',
   'الكلمات اللي بتعلّم الطلب في اللوحة إن كلامه مسيئ، عشان الأدمن يشوفه من غير ما يفتح كل طلب. الكلمة بتتقارن على ملاحظات العميل.', false)
on conflict (key) do nothing;
