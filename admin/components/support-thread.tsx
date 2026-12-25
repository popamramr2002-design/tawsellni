'use client';

import { useCallback, useEffect, useRef, useState } from 'react';
import { Badge, EmptyState, btnCls, cx, inputCls } from '@/components/kit';
import { VoiceNote } from '@/components/voice-note';
import { dateTime } from '@/lib/format';
import { requireClient } from '@/lib/settings';
import { NOT_WRITTEN, wrote } from '@/lib/write';
import { orderKindLabel, useServiceNames } from '@/lib/order-kinds';

/**
 * The support conversation with one person.
 *
 * One conversation per account, never one per order: a message may point at the
 * order it is about, and that reference is shown inside the single thread. Two
 * chats about the same subject is how a thread gets lost.
 *
 * A message that fails to send keeps its text in the box and says so. On a bad
 * connection at 2am the one thing that must not happen is losing what somebody
 * typed.
 */

export type SupportMessageRow = {
  id: string;
  thread_id: string;
  sender_id: string | null;
  sender_role: 'user' | 'admin';
  kind: 'text' | 'voice';
  media_path: string | null;
  duration_seconds: number | null;
  body: string;
  order_kind: string | null;
  order_id: string | null;
  read_at: string | null;
  created_at: string;
};

/** The two heights this thread is given. Whole class names so Tailwind keeps them. */
const HEIGHT_CLASS: Record<number, string> = {
  320: 'max-h-[320px]',
  380: 'max-h-[380px]',
};

export type SupportThreadHandle = {
  reload: () => void;
};

export function SupportThread({
  userId,
  userName,
  height = 320,
  orderRef,
  onActivity,
}: {
  userId: string;
  userName: string;
  /** Height of the message list, in px. */
  height?: number;
  /** When opened from an order, the order the next message is about. */
  orderRef?: {
    kind: string;
    id: string;
  } | null;
  onActivity?: () => void;
}) {
  const serviceNames = useServiceNames();
  const [threadId, setThreadId] = useState<string | null>(null);
  const [messages, setMessages] = useState<SupportMessageRow[]>([]);
  const [draft, setDraft] = useState('');
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [sendError, setSendError] = useState<string | null>(null);
  const [sending, setSending] = useState(false);
  const listRef = useRef<HTMLDivElement | null>(null);

  const load = useCallback(async () => {
    const sb = requireClient();
    try {
      const { data: thread, error: threadError } = await sb
        .from('support_threads')
        .select('id, status, last_message_at')
        .eq('user_id', userId)
        .maybeSingle();
      if (threadError) throw new Error(threadError.message);

      if (!thread) {
        setThreadId(null);
        setMessages([]);
        setError(null);
        return;
      }

      const id = (thread as { id: string }).id;
      setThreadId(id);

      const { data: rows, error: messagesError } = await sb
        .from('support_messages')
        .select(
          'id, thread_id, sender_id, sender_role, kind, media_path, duration_seconds, body, order_kind, order_id, read_at, created_at',
        )
        .eq('thread_id', id)
        .order('created_at', { ascending: true })
        .limit(300);
      if (messagesError) throw new Error(messagesError.message);

      const list = (rows ?? []) as SupportMessageRow[];
      setMessages(list);
      setError(null);

      // Opening the conversation is the admin reading it.
      const unread = list.filter((row) => row.sender_role === 'user' && row.read_at == null).map((row) => row.id);
      if (unread.length > 0) {
        await sb
          .from('support_messages')
          .update({ read_at: new Date().toISOString() })
          .in('id', unread)
          .select('id');
      }
    } catch (err) {
      setError(err instanceof Error ? err.message : 'تعذّر تحميل المحادثة');
    } finally {
      setLoading(false);
    }
  }, [userId]);

  useEffect(() => {
    setLoading(true);
    setDraft('');
    setSendError(null);
    void load();
  }, [load]);

  // New messages land here without a reload; no realtime polish needed yet.
  useEffect(() => {
    const timer = window.setInterval(() => {
      void load();
    }, 12000);
    return () => window.clearInterval(timer);
  }, [load]);

  useEffect(() => {
    const node = listRef.current;
    if (node) node.scrollTop = node.scrollHeight;
  }, [messages.length]);

  const send = async () => {
    const body = draft.trim();
    if (!body) return;
    const sb = requireClient();
    setSending(true);
    setSendError(null);
    try {
      let id = threadId;
      if (!id) {
        const { data, error: openError } = await sb
          .from('support_threads')
          .insert({ user_id: userId })
          .select('id')
          .single();
        if (openError) throw new Error(openError.message);
        id = (data as { id: string }).id;
        setThreadId(id);
      }
      const { data: auth } = await sb.auth.getUser();
      const { data: inserted, error: insertError } = await sb
        .from('support_messages')
        .insert({
          thread_id: id,
          sender_id: auth.user?.id ?? null,
          sender_role: 'admin',
          body,
          order_kind: orderRef?.kind ?? null,
          order_id: orderRef?.id ?? null,
        })
        .select('id');
      if (insertError) throw new Error(insertError.message);
      if (!wrote(inserted)) throw new Error(`تعذّر إرسال الرد: ${NOT_WRITTEN}`);
      setDraft('');
      await load();
      onActivity?.();
    } catch (err) {
      // The text stays in the box, and the failure is said out loud.
      setSendError(
        err instanceof Error
          ? `ما اتبعتتش: ${err.message} — النص لسه مكانه، جرّب تاني.`
          : 'ما اتبعتتش. النص لسه مكانه، جرّب تاني.',
      );
    } finally {
      setSending(false);
    }
  };

  return (
    <div className="flex flex-col gap-2">
      {error ? <EmptyState title="تعذّر تحميل المحادثة" message={error} /> : null}
      <div
        ref={listRef}
        className={`flex min-h-[140px] flex-col gap-2 overflow-y-auto rounded-lg border border-line p-3 ${
          HEIGHT_CLASS[height] ?? 'max-h-[320px]'
        }`}
      >
        {loading ? (
          <p className="m-0 text-xs text-muted">جارٍ التحميل…</p>
        ) : messages.length === 0 ? (
          <p className="m-0 text-xs text-muted">
            {`مفيش رسائل مع ${userName} لسه. لو كتبت هنا، المحادثة بتفتح على حسابه وتوصله في الإشعارات.`}
          </p>
        ) : (
          messages.map((message) => (
            <div
              key={message.id}
              className={cx(
                'max-w-[85%] rounded-xl px-3 py-2',
                message.sender_role === 'admin'
                  ? 'self-end bg-brand text-white'
                  : 'self-start border border-line bg-surface',
              )}
            >
              <div className="text-2xs opacity-70">{message.sender_role === 'admin' ? 'الدعم' : userName}</div>
              {message.kind === 'voice' && message.media_path ? (
                <VoiceNote
                  path={message.media_path}
                  duration={message.duration_seconds}
                  tone={message.sender_role === 'admin' ? 'onBrand' : 'light'}
                />
              ) : (
                <div className="whitespace-pre-wrap text-sm">{message.body}</div>
              )}
              <div className="mt-0.5 flex flex-wrap items-center gap-1.5 text-2xs opacity-60">
                <span>{dateTime(message.created_at)}</span>
                {message.order_kind && message.order_id ? (
                  <span>{`· بخصوص ${orderKindLabel(message.order_kind, serviceNames)} ${message.order_id.slice(0, 8)}`}</span>
                ) : null}
              </div>
            </div>
          ))
        )}
      </div>
      {sendError ? (
        <p className="m-0 text-xs text-danger">
          {sendError}
        </p>
      ) : null}
      {orderRef ? (
        <p className="m-0 text-2xs text-muted">
          <Badge tone="info">{`الرسالة الجاية بتشاور على ${orderKindLabel(orderRef.kind, serviceNames)} ${orderRef.id.slice(0, 8)}`}</Badge>
        </p>
      ) : null}
      <div className="flex items-end gap-2">
        <textarea
          className={cx(inputCls, 'min-h-[52px] flex-1')}
          placeholder="اكتب رد الدعم…"
          value={draft}
          onChange={(event) => setDraft(event.target.value)}
        />
        <button
          type="button"
          className={cx(btnCls, sending && 'opacity-60')}
          disabled={sending}
          onClick={() => void send()}
        >
          إرسال
        </button>
      </div>
    </div>
  );
}
