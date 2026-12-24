-- ═══════════════════════════════════════════════════════════════════════════
-- 20270179_voice_notes.sql — a message can be a voice note
-- ═══════════════════════════════════════════════════════════════════════════
-- «هل هناك امكانية لارسال رسائل صوتية داخل الشات»
--
-- The reason this is necessary and not pleasant: the cook is a woman cooking at
-- home, and not every one of them is comfortable typing on a phone. A voice
-- note lets her hear «مش عايزة بصل» and answer in her own voice.
--
-- So a voice note is a *message kind*, not a feature beside the chat:
--   - the same row, the same from_user/to_user/order reference, the same RLS;
--   - a private bucket and signed URLs — never a public one. An audio file in a
--     public bucket is a recording of a customer that anyone with the link can
--     play;
--   - the object path carries the audience, and a trigger refuses a row whose
--     path does not match the conversation it claims to belong to.
--
-- The recorder is a separate piece and needs a real device. This file is the
-- schema and the storage rule.
--
-- Idempotent: re-running the file is a no-op.
-- ═══════════════════════════════════════════════════════════════════════════

-- ── 1. Message kind on both conversations ──────────────────────────────────

alter table public.support_messages
  add column if not exists kind text not null default 'text',
  add column if not exists media_path text,
  add column if not exists duration_seconds integer;

alter table public.order_messages
  add column if not exists kind text not null default 'text',
  add column if not exists media_path text,
  add column if not exists duration_seconds integer;

-- 2 minutes is the ceiling the column allows while he decides between one and
-- two. Tightening it later is a one-line change and never rewrites a row that
-- is already inside the old limit.
update public.support_messages set kind = 'text' where kind is null;
update public.order_messages set kind = 'text' where kind is null;

alter table public.support_messages drop constraint if exists support_messages_kind_check;
alter table public.support_messages
  add constraint support_messages_kind_check check (kind in ('text', 'voice'));

alter table public.order_messages drop constraint if exists order_messages_kind_check;
alter table public.order_messages
  add constraint order_messages_kind_check check (kind in ('text', 'voice'));

alter table public.support_messages drop constraint if exists support_messages_duration_check;
alter table public.support_messages
  add constraint support_messages_duration_check
  check (duration_seconds is null or (duration_seconds > 0 and duration_seconds <= 120));

alter table public.order_messages drop constraint if exists order_messages_duration_check;
alter table public.order_messages
  add constraint order_messages_duration_check
  check (duration_seconds is null or (duration_seconds > 0 and duration_seconds <= 120));

-- A text message has words; a voice message has a file. Neither can be empty,
-- and a voice row cannot pretend to have no recording.
alter table public.support_messages drop constraint if exists support_messages_body_check;
alter table public.support_messages
  add constraint support_messages_body_check check (
    (kind = 'text' and length(btrim(body)) > 0)
    or (kind = 'voice' and media_path is not null and length(btrim(media_path)) > 0)
  );

alter table public.order_messages drop constraint if exists order_messages_body_check;
alter table public.order_messages
  add constraint order_messages_body_check check (
    (kind = 'text' and length(btrim(body)) > 0)
    or (kind = 'voice' and media_path is not null and length(btrim(media_path)) > 0)
  );

comment on column public.order_messages.kind is
  'text | voice. A voice note is the same message with a file instead of words: same from_user/to_user/order, same RLS.';
comment on column public.order_messages.media_path is
  'Object path inside the private chat-voice bucket. The path names the audience: support/<user_id>/… or order/<kind>/<order_id>/…, and a trigger refuses a path that does not match the conversation.';

-- ── 2. The private bucket ──────────────────────────────────────────────────
-- Public on purpose? No: public = false. Playback is a short signed URL that
-- only a party can mint, and the file cannot be fetched without one.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'chat-voice',
  'chat-voice',
  false,
  5242880, -- 5 MB: two minutes of a phone voice memo, with room to spare
  array['audio/m4a', 'audio/mp4', 'audio/aac', 'audio/mpeg', 'audio/ogg', 'audio/opus', 'audio/webm']
)
on conflict (id) do update
  set public = false,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

-- ── 3. Who may read or write an object ─────────────────────────────────────
-- The path is the permission: `support/<user_id>/…` belongs to one person and
-- the admin; `order/<kind>/<order_id>/…` belongs to the parties of that order
-- and the admin. Nothing else is reachable, even with a guessed path.

drop policy if exists "chat voice: party reads" on storage.objects;
create policy "chat voice: party reads" on storage.objects
  for select to authenticated
  using (
    bucket_id = 'chat-voice'
    and (
      public.is_admin()
      or (
        (storage.foldername(name))[1] = 'support'
        and (storage.foldername(name))[2] = auth.uid()::text
      )
      or (
        (storage.foldername(name))[1] = 'order'
        -- The cast is guarded: a malformed path is refused, not raised, so a
        -- broken object name cannot make every read on the bucket fail.
        and (storage.foldername(name))[3] ~ '^[0-9a-fA-F-]{36}$'
        and public.order_party_role(
          (storage.foldername(name))[2],
          ((storage.foldername(name))[3])::uuid,
          auth.uid()
        ) is not null
      )
    )
  );

drop policy if exists "chat voice: owner uploads support" on storage.objects;
create policy "chat voice: owner uploads support" on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'chat-voice'
    and (storage.foldername(name))[1] = 'support'
    and (storage.foldername(name))[2] = auth.uid()::text
  );

drop policy if exists "chat voice: party uploads order" on storage.objects;
create policy "chat voice: party uploads order" on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'chat-voice'
    and (storage.foldername(name))[1] = 'order'
    and (storage.foldername(name))[3] ~ '^[0-9a-fA-F-]{36}$'
    and public.order_party_role(
      (storage.foldername(name))[2],
      ((storage.foldername(name))[3])::uuid,
      auth.uid()
    ) is not null
  );

-- No update and no delete policy: a recording of somebody is not something a
-- client can overwrite or erase.

-- ── 4. The row and the file must agree ─────────────────────────────────────

create or replace function public.chat_voice_path_matches()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  expected text;
begin
  if new.kind is distinct from 'voice' then
    return new;
  end if;

  if tg_table_name = 'support_messages' then
    select 'support/' || t.user_id::text || '/'
      into expected
      from public.support_threads t
     where t.id = new.thread_id;
  else
    expected := 'order/' || new.order_kind || '/' || new.order_id::text || '/';
  end if;

  if expected is null then
    raise exception 'voice note has no conversation to belong to';
  end if;

  if new.media_path is null or position(expected in new.media_path) <> 1 then
    raise exception
      'voice note path % does not belong to this conversation (expected %)',
      coalesce(new.media_path, '<null>'), expected;
  end if;

  return new;
end;
$$;

drop trigger if exists support_message_voice_path on public.support_messages;
create trigger support_message_voice_path
  before insert or update of media_path, kind on public.support_messages
  for each row execute function public.chat_voice_path_matches();

drop trigger if exists order_message_voice_path on public.order_messages;
create trigger order_message_voice_path
  before insert or update of media_path, kind on public.order_messages
  for each row execute function public.chat_voice_path_matches();

comment on function public.chat_voice_path_matches() is
  'Refuses a voice message whose storage path does not start with its own conversation prefix, so a row can never point at another person''s recording.';
