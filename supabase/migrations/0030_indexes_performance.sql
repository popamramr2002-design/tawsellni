-- Phase A — Step 3: hot-path indexes for the lists the new screens load on open.
--
-- notifications has `read_at` (a nullable timestamptz) instead of an is_read
-- boolean, so the unread index is partial on `read_at is null`, which gives the
-- same "unread first" plan without a column that can drift out of sync.

create index if not exists requests_status_created_idx
  on public.requests (status, created_at desc);

create index if not exists offers_request_id_idx
  on public.offers (request_id);

create index if not exists notifications_user_unread_idx
  on public.notifications (user_id, created_at desc)
  where read_at is null;

create index if not exists messages_order_created_perf_idx
  on public.messages (order_id, created_at);
