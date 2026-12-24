'use client';

import { useCallback, useEffect, useMemo, useState } from 'react';
import Link from 'next/link';
import { Badge, EmptyState, ErrorState, PageHeader, Panel, SkeletonTable, Tabs, cx, ghostCls, inputCls } from '@/components/kit';
import { SupportThread } from '@/components/support-thread';
import { dateTime } from '@/lib/format';
import { requireClient } from '@/lib/settings';

/**
 * The support queue: one row per person who has a conversation with the admin.
 *
 * An unanswered conversation is the thing that goes stale, so this page is a
 * queue ordered by what is waiting — «اللي محتاج رد» first — not a search box.
 * A message may reference an order; the conversation stays one per person.
 */

type ThreadRow = {
  id: string;
  user_id: string;
  user_name: string | null;
  user_phone: string | null;
  user_role: string | null;
  status: string;
  last_message_at: string | null;
  last_message_role: 'user' | 'admin' | null;
  unread_for_admin: number;
  unread_for_user: number;
  last_body: string | null;
  last_order_kind: string | null;
  last_order_id: string | null;
};

const ROLE_LABEL: Record<string, string> = {
  rider: 'عميل',
  customer: 'عميل',
  captain: 'كابتن',
  delivery_agent: 'مندوب',
  cook: 'طباخة',
  kitchen: 'مطبخ',
  parent: 'ولي أمر',
  admin: 'أدمن',
};

const ORDER_LABEL: Record<string, string> = {
  ride: 'مشوار',
  shipment: 'شحنة',
  grocery: 'طازة',
  school: 'مدرسة',
};

export default function SupportPage() {
  const [rows, setRows] = useState<ThreadRow[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [filter, setFilter] = useState<'waiting' | 'all'>('waiting');
  const [query, setQuery] = useState('');
  const [selected, setSelected] = useState<string | null>(null);

  const load = useCallback(async () => {
    const sb = requireClient();
    const { data, error: readError } = await sb
      .from('support_thread_overview')
      .select(
        'id, user_id, user_name, user_phone, user_role, status, last_message_at, last_message_role, unread_for_admin, unread_for_user, last_body, last_order_kind, last_order_id',
      )
      .order('last_message_at', { ascending: false, nullsFirst: false })
      .limit(200);
    if (readError) {
      setError(readError.message);
      setLoading(false);
      return;
    }
    setRows((data ?? []) as ThreadRow[]);
    setError(null);
    setLoading(false);
  }, []);

  useEffect(() => {
    void load();
  }, [load]);

  // Deep link from an order: /support?user=<id> opens that conversation.
  useEffect(() => {
    if (typeof window === 'undefined') return;
    const target = new URLSearchParams(window.location.search).get('user');
    if (target) {
      setSelected(target);
      setFilter('all');
    }
  }, []);

  useEffect(() => {
    const timer = window.setInterval(() => {
      void load();
    }, 20000);
    return () => window.clearInterval(timer);
  }, [load]);

  const waiting = useMemo(() => rows.filter((row) => row.unread_for_admin > 0), [rows]);

  const visible = useMemo(() => {
    const base = filter === 'waiting' ? waiting : rows;
    const needle = query.trim();
    if (!needle) return base;
    return base.filter((row) => {
      const haystack = `${row.user_name ?? ''} ${row.user_phone ?? ''}`.toLowerCase();
      return haystack.includes(needle.toLowerCase());
    });
  }, [filter, rows, waiting, query]);

  const active = useMemo(() => rows.find((row) => row.user_id === selected) ?? null, [rows, selected]);

  return (
    <div className="flex flex-col gap-4">
      <PageHeader
        title="محادثات الدعم"
        subtitle="محادثة واحدة لكل حساب — عميل، كابتن، مندوب، أو طباخة. أي رسالة تقدر تشاور على الطلب اللي هي بخصوصه."
        actions={
          <Link className={ghostCls} href="/complaints">
            الشكاوى الرسمية
          </Link>
        }
      />

      <div className="grid gap-4 lg:grid-cols-[minmax(0,360px)_minmax(0,1fr)]">
        <Panel
          title="الصف"
          description="اللي محتاج رد الأول."
          actions={
            <input
              className={cx(inputCls, 'w-36')}
              placeholder="اسم أو رقم…"
              value={query}
              onChange={(event) => setQuery(event.target.value)}
            />
          }
        >
          <Tabs
            items={[
              { id: 'waiting', label: 'محتاج رد', count: waiting.length },
              { id: 'all', label: 'الكل', count: rows.length },
            ]}
            active={filter}
            onChange={(id) => setFilter(id as 'waiting' | 'all')}
          />
          <div className="mt-3 flex flex-col gap-2">
            {loading ? <SkeletonTable rows={4} cols={2} /> : null}
            {error ? <ErrorState message={error} onRetry={() => void load()} /> : null}
            {!loading && !error && visible.length === 0 ? (
              <EmptyState
                title={filter === 'waiting' ? 'مفيش حد مستني رد' : 'مفيش محادثات'}
                message={
                  filter === 'waiting'
                    ? 'كل الرسائل اتجاوبت عليها. المحادثة الجديدة بتظهر هنا أول ما حد يكتب.'
                    : 'أول رسالة من أي مستخدم بتفتح محادثة هنا.'
                }
              />
            ) : null}
            {visible.map((row) => (
              <button
                key={row.id}
                type="button"
                onClick={() => setSelected(row.user_id)}
                className={cx(
                  'rounded-lg border p-2.5 text-start transition',
                  row.user_id === selected
                    ? 'border-brand bg-surface2'
                    : 'border-line hover:border-brand',
                )}
              >
                <div className="flex items-center justify-between gap-2">
                  <span className="flex items-center gap-1.5 text-sm font-semibold text-ink">
                    {row.user_name ?? row.user_phone ?? row.user_id.slice(0, 6)}
                    {row.user_role ? (
                      <Badge tone="neutral">{ROLE_LABEL[row.user_role] ?? row.user_role}</Badge>
                    ) : null}
                  </span>
                  {row.unread_for_admin > 0 ? <Badge tone="danger">{`${row.unread_for_admin} جديد`}</Badge> : null}
                </div>
                <div className="mt-0.5 truncate text-xs text-muted">
                  {row.last_body ?? '—'}
                </div>
                <div className="mt-1 flex flex-wrap items-center gap-2 text-2xs text-muted">
                  <span>{row.last_message_at ? dateTime(row.last_message_at) : '—'}</span>
                  {row.last_message_role === 'admin' ? <span>· آخر رسالة من الدعم</span> : <span>· آخر رسالة من المستخدم</span>}
                  {row.last_order_kind && row.last_order_id ? (
                    <span>{`· ${ORDER_LABEL[row.last_order_kind] ?? row.last_order_kind} ${row.last_order_id.slice(0, 8)}`}</span>
                  ) : null}
                </div>
              </button>
            ))}
          </div>
        </Panel>

        <Panel
          title={active ? (active.user_name ?? active.user_phone ?? 'محادثة') : 'المحادثة'}
          description={
            active
              ? `${active.user_phone ?? '—'} · ${ROLE_LABEL[active.user_role ?? ''] ?? active.user_role ?? '—'}`
              : 'اختار حد من الصف، أو افتح المحادثة من صفحة الشخص.'
          }
          actions={
            active ? (
              <Link className={ghostCls} href={`/users?user=${active.user_id}`}>
                صفحة الشخص
              </Link>
            ) : null
          }
        >
          {active ? (
            <SupportThread
              userId={active.user_id}
              userName={active.user_name ?? active.user_phone ?? 'المستخدم'}
              height={380}
              onActivity={() => void load()}
            />
          ) : (
            <EmptyState title="مفيش محادثة مفتوحة" message="اختار محادثة من الصف على الشمال." />
          )}
        </Panel>
      </div>
    </div>
  );
}
