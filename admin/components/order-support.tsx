'use client';

import { useCallback, useEffect, useMemo, useState } from 'react';
import Link from 'next/link';
import { Badge, EmptyState, Panel, btnCls, cx, ghostCls, inputCls } from '@/components/kit';
import { useToast } from '@/components/toast';
import { dateTime } from '@/lib/format';
import { requireClient } from '@/lib/settings';
import { NOT_WRITTEN, wrote } from '@/lib/write';
import { orderKindLabel, useServiceNames } from '@/lib/order-kinds';

/**
 * What an order detail says about the people on it.
 *
 * The order is a view onto the person, not a separate record. So this block
 * carries, for the customer and for the courier:
 *   - the admin's notes on that account, which accumulate across orders, plus
 *     a box to add one (the note is written on the person and remembers this
 *     order as where it came from);
 *   - the state of their one support conversation with the admin, with a way
 *     through to it. There is no second chat on the order itself: two chats
 *     about the same subject is how a thread gets lost.
 *
 * Ratings are a different thing and are not touched here.
 */

export type SupportOrderKind = 'ride' | 'shipment' | 'grocery' | 'school';

export type SupportPerson = {
  id: string | null;
  name: string;
  party: 'customer' | 'courier';
};

type Note = {
  id: string;
  user_id: string;
  note: string;
  tag: string | null;
  order_kind: string | null;
  order_id: string | null;
  created_at: string;
};

type ThreadSummary = {
  user_id: string;
  status: string;
  last_message_at: string | null;
  last_message_role: 'user' | 'admin' | null;
  unread_for_admin: number;
  last_body: string | null;
};

const TAGS: { id: string; label: string }[] = [
  { id: '', label: 'بدون تصنيف' },
  { id: 'cancellations', label: 'إلغاءات متكررة' },
  { id: 'dispute', label: 'نزاع' },
  { id: 'warning', label: 'إنذار' },
  { id: 'praise', label: 'شكر' },
];

const TAG_LABEL = new Map(TAGS.filter((tag) => tag.id).map((tag) => [tag.id, tag.label]));

export function OrderSupportPanel({
  orderKind,
  orderId,
  people,
}: {
  orderKind: SupportOrderKind;
  orderId: string;
  /** The customer, and the courier when this order has one. */
  people: SupportPerson[];
}) {
  const toast = useToast();
  const serviceNames = useServiceNames();
  const parties = useMemo(
    () => people.filter((person): person is SupportPerson & { id: string } => Boolean(person.id)),
    [people],
  );
  const partyKey = parties.map((person) => `${person.party}:${person.id}`).join('|');

  const [notes, setNotes] = useState<Note[]>([]);
  const [threads, setThreads] = useState<ThreadSummary[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [draft, setDraft] = useState<Record<string, string>>({});
  const [tag, setTag] = useState<Record<string, string>>({});

  const threadByUser = useMemo(() => {
    const map = new Map<string, ThreadSummary>();
    for (const thread of threads) map.set(thread.user_id, thread);
    return map;
  }, [threads]);

  const load = useCallback(async () => {
    const ids = parties.map((person) => person.id);
    if (ids.length === 0) {
      setNotes([]);
      setThreads([]);
      setLoading(false);
      return;
    }
    const sb = requireClient();
    try {
      const [notesRes, threadsRes] = await Promise.all([
        sb
          .from('admin_notes')
          .select('id, user_id, note, tag, order_kind, order_id, created_at')
          .in('user_id', ids)
          .order('created_at', { ascending: false })
          .limit(60),
        sb
          .from('support_thread_overview')
          .select('user_id, status, last_message_at, last_message_role, unread_for_admin, last_body')
          .in('user_id', ids),
      ]);
      if (notesRes.error) throw new Error(notesRes.error.message);
      if (threadsRes.error) throw new Error(threadsRes.error.message);
      setNotes((notesRes.data ?? []) as Note[]);
      setThreads((threadsRes.data ?? []) as ThreadSummary[]);
      setError(null);
    } catch (err) {
      setError(err instanceof Error ? err.message : 'تعذّر تحميل الملاحظات والمحادثات');
    } finally {
      setLoading(false);
    }
  }, [partyKey]); // eslint-disable-line react-hooks/exhaustive-deps

  useEffect(() => {
    setLoading(true);
    void load();
  }, [load]);

  const addNote = async (person: SupportPerson & { id: string }) => {
    const text = (draft[person.id] ?? '').trim();
    if (!text) {
      toast.error('اكتب نص الملاحظة.');
      return;
    }
    const sb = requireClient();
    const { data: written, error: insertError } = await sb
      .from('admin_notes')
      .insert({
        user_id: person.id,
        note: text,
        tag: tag[person.id] || null,
        order_kind: orderKind,
        order_id: orderId,
      })
      .select('id');
    if (insertError) {
      toast.error(`تعذّر حفظ الملاحظة: ${insertError.message}`);
      return;
    }
    if (!wrote(written)) {
      toast.error(`تعذّر حفظ الملاحظة: ${NOT_WRITTEN}`);
      return;
    }
    toast.success('تم حفظ الملاحظة على حساب الشخص');
    setDraft((prev) => ({ ...prev, [person.id]: '' }));
    void load();
  };

  return (
    <Panel
      title="الناس على الطلب"
      description="ملاحظاتك على الحساب نفسه، ومحادثة الدعم الخاصة بيه. الملاحظة بتتكتب على الشخص وبتفضل معاه في كل طلباته."
    >
      {error ? <EmptyState title="تعذّر التحميل" message={error} /> : null}
      {!loading && parties.length === 0 ? (
        <EmptyState title="مفيش حساب على الطلب" message="الطلب ده ملوش عميل أو مندوب مربوطين." />
      ) : null}
      <div className="flex flex-col gap-5">
        {parties.map((person) => {
          const list = notes.filter((note) => note.user_id === person.id);
          const thread = threadByUser.get(person.id);
          return (
            <div key={person.id} className="flex flex-col gap-2 border-b border-line pb-4 last:border-b-0 last:pb-0">
              <div className="flex flex-wrap items-center gap-2">
                <strong className="text-ink">{person.name}</strong>
                <Badge tone="neutral">{person.party === 'customer' ? 'عميل' : 'مندوب'}</Badge>
                {list.length > 0 ? <Badge tone="warn">{`${list.length} ملاحظة`}</Badge> : null}
                {thread && thread.unread_for_admin > 0 ? (
                  <Badge tone="danger">{`${thread.unread_for_admin} رسالة جديدة`}</Badge>
                ) : null}
              </div>

              {list.length === 0 ? (
                <p className="m-0 text-xs text-muted">لا ملاحظات على الشخص ده.</p>
              ) : (
                <ul className="m-0 flex list-none flex-col gap-2 p-0">
                  {list.slice(0, 8).map((note) => (
                    <li key={note.id} className="rounded-lg border border-line p-2">
                      <div className="flex flex-wrap items-center gap-2">
                        {note.tag && TAG_LABEL.has(note.tag) ? (
                          <Badge tone={note.tag === 'praise' ? 'ok' : note.tag === 'warning' ? 'danger' : 'info'}>
                            {TAG_LABEL.get(note.tag)}
                          </Badge>
                        ) : null}
                        <span className="text-2xs text-muted">{dateTime(note.created_at)}</span>
                        {note.order_kind && note.order_id && note.order_id !== orderId ? (
                          <span className="text-2xs text-muted">
                            {`من ${orderKindLabel(note.order_kind, serviceNames)} ${note.order_id.slice(0, 8)}`}
                          </span>
                        ) : null}
                        {note.order_id === orderId ? (
                          <span className="text-2xs text-muted">· من الطلب ده</span>
                        ) : null}
                      </div>
                      <div className="text-sm text-ink">{note.note}</div>
                    </li>
                  ))}
                </ul>
              )}

              <div className="flex flex-col gap-2 sm:flex-row">
                <textarea
                  className={cx(inputCls, 'min-h-[60px] flex-1')}
                  placeholder="ألغى ٤ رحلات في أسبوع…"
                  value={draft[person.id] ?? ''}
                  onChange={(event) => setDraft((prev) => ({ ...prev, [person.id]: event.target.value }))}
                />
                <div className="flex items-start gap-2">
                  <select
                    className={inputCls}
                    value={tag[person.id] ?? ''}
                    onChange={(event) => setTag((prev) => ({ ...prev, [person.id]: event.target.value }))}
                  >
                    {TAGS.map((item) => (
                      <option key={item.id} value={item.id}>
                        {item.label}
                      </option>
                    ))}
                  </select>
                  <button type="button" className={btnCls} onClick={() => void addNote(person)}>
                    حفظ
                  </button>
                </div>
              </div>

              <div className="flex flex-wrap items-center gap-2 rounded-lg bg-surface2 p-2">
                <span className="text-xs text-muted">
                  {thread?.last_body
                    ? `آخر رسالة: ${thread.last_body.slice(0, 70)}`
                    : 'مفيش محادثة دعم لسه على الحساب ده.'}
                </span>
                {thread?.last_message_at ? (
                  <span className="text-2xs text-muted">{dateTime(thread.last_message_at)}</span>
                ) : null}
                <Link className={ghostCls} href={`/support?user=${person.id}`}>
                  افتح المحادثة
                </Link>
                <Link className={ghostCls} href={`/users?user=${person.id}`}>
                  صفحة الشخص
                </Link>
              </div>
            </div>
          );
        })}
      </div>
    </Panel>
  );
}
