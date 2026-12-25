'use client';

import { useCallback, useEffect, useMemo, useState } from 'react';
import Link from 'next/link';
import { Badge, EmptyState, Panel, Tabs, btnCls, cx, ghostCls, inputCls } from '@/components/kit';
import { VoiceNote } from '@/components/voice-note';
import { useToast } from '@/components/toast';
import { dateTime } from '@/lib/format';
import { requireClient } from '@/lib/settings';
import { NOT_WRITTEN, wrote } from '@/lib/write';

/**
 * The conversation between the parties on one order.
 *
 * «الشات يكون مسجل فى الرحلة»: the conversation is part of the order's record.
 * Readable for ever, never deleted, and the admin sees all of it because he
 * arbitrates. Writing is open while the order is live and closes when it is
 * delivered — after that the app offers support instead of an input box.
 *
 * A participant only ever sees the pairs they are in. This panel is the admin's
 * view, so it shows every pair of the order — and when he writes, the message
 * carries `sender_role = 'support'`, so it renders as «الدعم» and never as one
 * of the parties.
 */

export type OrderChatKind = 'ride' | 'kitchen' | 'shipment' | 'grocery' | 'school';

type Message = {
  id: string;
  from_user: string | null;
  to_user: string;
  sender_role: 'customer' | 'cook' | 'courier' | 'support';
  kind: 'text' | 'voice';
  media_path: string | null;
  duration_seconds: number | null;
  body: string;
  read_at: string | null;
  created_at: string;
};

const ROLE_LABEL: Record<Message['sender_role'], string> = {
  customer: 'العميل',
  cook: 'الطباخة',
  courier: 'المندوب',
  support: 'الدعم',
};

const ROLE_TONE: Record<Message['sender_role'], 'info' | 'ok' | 'warn' | 'danger' | 'neutral'> = {
  customer: 'info',
  cook: 'ok',
  courier: 'warn',
  support: 'danger',
};

type Party = { id: string; role: 'customer' | 'cook' | 'courier'; label: string };

export function OrderChatPanel({
  orderKind,
  orderId,
  parties,
}: {
  orderKind: OrderChatKind;
  orderId: string;
  /** The parties on this order, with the name each one shows under. */
  parties: Party[];
}) {
  const toast = useToast();
  const [messages, setMessages] = useState<Message[]>([]);
  const [isOpen, setIsOpen] = useState(true);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [activePair, setActivePair] = useState<string>('');
  const [draft, setDraft] = useState('');
  const [sending, setSending] = useState(false);

  const pairKey = parties.map((party) => `${party.role}:${party.id}`).join('|');

  // Every pair of parties on this order: the cook never sees the pair she is
  // not in, and neither does anyone else.
  const pairs = useMemo(() => {
    const list: { key: string; label: string; a: Party; b: Party }[] = [];
    for (let i = 0; i < parties.length; i += 1) {
      for (let j = i + 1; j < parties.length; j += 1) {
        const a = parties[i];
        const b = parties[j];
        list.push({ key: `${a.id}~${b.id}`, label: `${a.label} ↔ ${b.label}`, a, b });
      }
    }
    return list;
  }, [parties]);

  const load = useCallback(async () => {
    const sb = requireClient();
    try {
      const [messagesRes, openRes] = await Promise.all([
        sb
          .from('order_messages')
          .select(
            'id, from_user, to_user, sender_role, kind, media_path, duration_seconds, body, read_at, created_at',
          )
          .eq('order_kind', orderKind)
          .eq('order_id', orderId)
          .order('created_at', { ascending: true })
          .limit(300),
        sb.rpc('order_chat_open', { p_order_kind: orderKind, p_order_id: orderId }),
      ]);
      if (messagesRes.error) throw new Error(messagesRes.error.message);
      setMessages((messagesRes.data ?? []) as Message[]);
      if (!openRes.error) setIsOpen(Boolean(openRes.data));
      setError(null);
    } catch (err) {
      setError(err instanceof Error ? err.message : 'تعذّر تحميل المحادثة');
    } finally {
      setLoading(false);
    }
  }, [orderKind, orderId]);

  useEffect(() => {
    setLoading(true);
    void load();
  }, [load]);

  useEffect(() => {
    const timer = window.setInterval(() => {
      void load();
    }, 15000);
    return () => window.clearInterval(timer);
  }, [load]);

  useEffect(() => {
    if (pairs.length > 0 && !pairs.some((pair) => pair.key === activePair)) {
      setActivePair(pairs[0].key);
    }
  }, [pairs, activePair]);

  const active = pairs.find((pair) => pair.key === activePair) ?? null;

  const inPair = useCallback(
    (message: Message, pair: { a: Party; b: Party }) =>
      (message.from_user === pair.a.id && message.to_user === pair.b.id) ||
      (message.from_user === pair.b.id && message.to_user === pair.a.id),
    [],
  );

  const visible = active ? messages.filter((message) => inPair(message, active)) : messages;

  const labelFor = (role: Message['sender_role'], userId: string | null) => {
    if (role === 'support') return 'الدعم';
    const party = parties.find((candidate) => candidate.id === userId);
    return party ? `${ROLE_LABEL[role]} — ${party.label}` : ROLE_LABEL[role];
  };

  const send = async () => {
    const body = draft.trim();
    if (!body || !active) return;
    const sb = requireClient();
    setSending(true);
    try {
      const { data: auth } = await sb.auth.getUser();
      const adminId = auth.user?.id ?? null;
      // Support writes to one party at a time: the one who asked, addressed in
      // the pair they are in. The role says support, so it cannot be mistaken
      // for the other party's words.
      const { data: inserted, error: insertError } = await sb
        .from('order_messages')
        .insert({
          order_kind: orderKind,
          order_id: orderId,
          from_user: adminId,
          to_user: active.a.id,
          sender_role: 'support',
          body,
        })
        .select('id');
      if (insertError) throw new Error(insertError.message);
      if (!wrote(inserted)) throw new Error(`تعذّر إرسال الرسالة: ${NOT_WRITTEN}`);
      setDraft('');
      await load();
    } catch (err) {
      toast.error(err instanceof Error ? err.message : 'تعذّر إرسال الرسالة');
    } finally {
      setSending(false);
    }
  };

  return (
    <Panel
      title="المحادثة على الطلب"
      description="بين العميل والطباخة، والطباخة والمندوب، والعميل والمندوب — كل ثنائية لوحدها، والكل متسجل على الطلب."
    >
      {error ? <EmptyState title="تعذّر التحميل" message={error} /> : null}
      {!error && parties.length < 2 ? (
        <EmptyState
          title="مفيش محادثة على الطلب ده"
          message="محتاج طرفين على الطلب. طلب من غير مندوب أو من غير عميل ملوش محادثة."
        />
      ) : null}
      {!error && parties.length >= 2 ? (
        <>
          {!isOpen ? (
            <div className="mb-3 rounded-lg border border-line bg-surface2 p-2.5 text-xs">
              <Badge tone="neutral">مقفولة</Badge>{' '}
              الطلب خلص، فالمحادثة بقت للقراءة بس — مسجّلة على الطلب ومحدش يقدر يمسحها. أي كلام جديد
              بعد كده بيبقى من صفحة الشخص ← محادثة الدعم.
            </div>
          ) : null}
          <Tabs
            items={pairs.map((pair) => ({ id: pair.key, label: pair.label }))}
            active={activePair}
            onChange={setActivePair}
          />
          <div className="mt-3 flex max-h-[320px] min-h-[120px] flex-col gap-2 overflow-y-auto rounded-lg border border-line p-3">
            {loading ? (
              <p className="m-0 text-xs text-muted">جارٍ التحميل…</p>
            ) : visible.length === 0 ? (
              <p className="m-0 text-xs text-muted">مفيش رسائل بين الطرفين دول لسه.</p>
            ) : (
              visible.map((message) => (
                <div
                  key={message.id}
                  className={cx(
                    'max-w-[85%] rounded-xl px-3 py-2',
                    message.sender_role === 'support'
                      ? 'self-end border border-line bg-surface2'
                      : 'self-start border border-line bg-surface',
                  )}
                >
                  <div className="text-2xs text-muted">{labelFor(message.sender_role, message.from_user)}</div>
                  {message.kind === 'voice' && message.media_path ? (
                    <VoiceNote path={message.media_path} duration={message.duration_seconds} />
                  ) : (
                    <div className="whitespace-pre-wrap text-sm text-ink">{message.body}</div>
                  )}
                  <div className="text-2xs text-muted">{dateTime(message.created_at)}</div>
                </div>
              ))
            )}
          </div>
          {active && isOpen ? (
            <div className="mt-3 flex items-end gap-2">
              <textarea
                className={cx(inputCls, 'min-h-[52px] flex-1')}
                placeholder="تكتب كالدعم — الرسالة بتظهر باسم «الدعم» مش باسم أي طرف…"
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
          ) : null}
          {active ? (
            <div className="mt-2 flex flex-wrap items-center gap-2">
              <Link className={ghostCls} href={`/users?user=${active.a.id}`}>
                صفحة {active.a.label}
              </Link>
              <Link className={ghostCls} href={`/users?user=${active.b.id}`}>
                صفحة {active.b.label}
              </Link>
            </div>
          ) : null}
        </>
      ) : null}
    </Panel>
  );
}
