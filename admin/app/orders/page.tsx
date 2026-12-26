'use client';

import { useEffect, useMemo, useRef, useState } from 'react';
import {
  Badge,
  EmptyState,
  ErrorState,
  Field,
  Modal,
  PageHeader,
  ListRow,
  ListRows,
  SkeletonTable,
  btnCls,
  cx,
  ghostCls,
  inputCls,
  tableCls,
  tdCls,
  thCls,
} from '@/components/kit';
import { ConfirmButton } from '@/components/confirm';
import { OrderChatPanel, type OrderChatKind } from '@/components/order-chat';
import { OrderSupportPanel, type SupportPerson } from '@/components/order-support';
import { useToast } from '@/components/toast';
import { dateTime, errorText, isoDay, money } from '@/lib/format';
import { requireClient } from '@/lib/settings';
import { useAsync } from '@/lib/use-async';
import { orderKindLabel, useServiceNames } from '@/lib/order-kinds';
import { statusOf, type StatusView } from '@/lib/status';

type Kind = 'ride' | 'shipment' | 'grocery' | 'school';

type OrderRow = {
  id: string;
  kind: Kind;
  userId: string | null;
  user: string;
  userPhone?: string;
  provider: string;
  status: string;
  total: number;
  created_at: string;
  /** What the customer wrote on the order. The admin reads it before deciding. */
  notes: string | null;
  detail: Record<string, unknown>;
};

const KIND_TONE: Record<Kind, 'info' | 'ok' | 'warn' | 'danger'> = {
  ride: 'info',
  shipment: 'warn',
  grocery: 'ok',
  school: 'danger',
};

const COMPLETED = new Set(['completed', 'delivered', 'paid', 'delivered_to_guardian']);
const CANCELLED = new Set(['cancelled', 'canceled', 'expired', 'rejected', 'failed', 'refunded']);
const CLOSED_STATUSES = new Set(['completed', 'delivered', 'closed', 'cancelled', 'canceled', 'refunded', 'rejected', 'returned', 'expired', 'failed']);
const ACTIVE = new Set(['draft', 'searching', 'offered', 'accepted', 'in_progress', 'arriving', 'arrived', 'started']);

const bucket = (status: string): 'active' | 'completed' | 'cancelled' => {
  const value = status.toLowerCase();
  if (COMPLETED.has(value)) return 'completed';
  if (CANCELLED.has(value)) return 'cancelled';
  if (ACTIVE.has(value)) return 'active';
  // Text statuses on shipments/grocery are free-form; anything not terminal is live.
  return 'active';
};

type Range = 'today' | 'week' | 'month' | 'custom';

const rangeBounds = (range: Range, customFrom: string, customTo: string): { from: Date; to: Date } => {
  const now = new Date();
  if (range === 'today') {
    return { from: new Date(isoDay(now)), to: now };
  }
  if (range === 'week') {
    return { from: new Date(now.getTime() - 7 * 86400000), to: now };
  }
  if (range === 'month') {
    return { from: new Date(now.getTime() - 30 * 86400000), to: now };
  }
  const from = customFrom ? new Date(customFrom) : new Date(now.getTime() - 7 * 86400000);
  const to = customTo ? new Date(`${customTo}T23:59:59`) : now;
  return { from, to };
};

const loadOrders = async (fromIso: string, toIso: string) => {
  const sb = requireClient();
  const [requests, trips, shipments, grocery, invoices] = await Promise.all([
    sb
      .from('requests')
      .select('id, rider_id, status, suggested_price, rider_price, pickup_address, drop_address, tier, created_at, service_type_id')
      .gte('created_at', fromIso)
      .lte('created_at', toIso)
      .order('created_at', { ascending: false })
      .limit(300),
    sb.from('trips').select('request_id, captain_id, final_price, accepted_at, completed_at, cancel_reason'),
    sb
      .from('shipments')
      .select('id, rider_id, carrier_id, status, price, created_at, pickup_address, drop_address, package_size, cancel_reason')
      .gte('created_at', fromIso)
      .lte('created_at', toIso)
      .order('created_at', { ascending: false })
      .limit(300),
    sb
      .from('grocery_orders')
      .select('id, user_id, status, total, created_at, notes, payment_method')
      .gte('created_at', fromIso)
      .lte('created_at', toIso)
      .order('created_at', { ascending: false })
      .limit(300),
    sb
      .from('school_invoices')
      .select('id, guardian_id, school_id, total, status, created_at, period, due_date, paid_at')
      .gte('created_at', fromIso)
      .lte('created_at', toIso)
      .order('created_at', { ascending: false })
      .limit(300),
  ]);

  for (const result of [requests, shipments, grocery, invoices]) {
    if (result.error) throw new Error(result.error.message);
  }

  const tripByRequest = new Map(
    ((trips.data ?? []) as {
      request_id: string;
      captain_id: string | null;
      final_price: number | null;
      accepted_at: string | null;
      completed_at: string | null;
      cancel_reason: string | null;
    }[]).map((trip) => [trip.request_id, trip]),
  );

  const rows: OrderRow[] = [];
  const userIds = new Set<string>();

  for (const request of (requests.data ?? []) as Record<string, unknown>[]) {
    const id = String(request.id);
    const trip = tripByRequest.get(id);
    if (request.rider_id) userIds.add(String(request.rider_id));
    if (trip?.captain_id) userIds.add(trip.captain_id);
    rows.push({
      id,
      kind: 'ride',
      userId: request.rider_id ? String(request.rider_id) : null,
      user: '',
      provider: '',
      status: String(request.status ?? 'draft'),
      total: Number(trip?.final_price ?? request.rider_price ?? request.suggested_price ?? 0),
      created_at: String(request.created_at),
      notes: typeof request.notes === 'string' && request.notes.trim() !== '' ? request.notes : null,
      detail: { ...request, trip: trip ?? null, captain_id: trip?.captain_id ?? null },
    });
  }

  for (const shipment of (shipments.data ?? []) as Record<string, unknown>[]) {
    if (shipment.rider_id) userIds.add(String(shipment.rider_id));
    if (shipment.carrier_id) userIds.add(String(shipment.carrier_id));
    rows.push({
      id: String(shipment.id),
      kind: 'shipment',
      userId: shipment.rider_id ? String(shipment.rider_id) : null,
      user: '',
      provider: '',
      status: String(shipment.status ?? 'pending'),
      total: Number(shipment.price ?? 0),
      created_at: String(shipment.created_at),
      notes: typeof shipment.notes === 'string' && shipment.notes.trim() !== '' ? shipment.notes : null,
      detail: shipment,
    });
  }

  for (const order of (grocery.data ?? []) as Record<string, unknown>[]) {
    if (order.user_id) userIds.add(String(order.user_id));
    rows.push({
      id: String(order.id),
      kind: 'grocery',
      userId: order.user_id ? String(order.user_id) : null,
      user: '',
      provider: '',
      status: String(order.status ?? 'pending'),
      total: Number(order.total ?? 0),
      created_at: String(order.created_at),
      notes: typeof order.notes === 'string' && order.notes.trim() !== '' ? order.notes : null,
      detail: order,
    });
  }

  for (const invoice of (invoices.data ?? []) as Record<string, unknown>[]) {
    if (invoice.guardian_id) userIds.add(String(invoice.guardian_id));
    rows.push({
      id: String(invoice.id),
      kind: 'school',
      userId: invoice.guardian_id ? String(invoice.guardian_id) : null,
      user: '',
      provider: '',
      status: String(invoice.status ?? 'pending'),
      total: Number(invoice.total ?? 0),
      created_at: String(invoice.created_at),
      notes: null,
      detail: invoice,
    });
  }

  const names = new Map<string, string>();
  const phones = new Map<string, string>();
  if (userIds.size > 0) {
    const { data } = await sb.from('users').select('id, name, phone').in('id', [...userIds]);
    for (const user of (data ?? []) as { id: string; name: string | null; phone: string | null }[]) {
      names.set(user.id, user.name ?? user.phone ?? user.id.slice(0, 6));
      if (user.phone) phones.set(user.id, user.phone);
    }
  }

  const captainIds = new Set<string>();
  for (const row of rows) {
    const captain = row.detail.captain_id ?? row.detail.carrier_id;
    if (typeof captain === 'string') captainIds.add(captain);
  }
  if (captainIds.size > 0) {
    const missing = [...captainIds].filter((id) => !names.has(id));
    if (missing.length > 0) {
      const { data } = await sb.from('users').select('id, name, phone').in('id', missing);
      for (const user of (data ?? []) as { id: string; name: string | null; phone: string | null }[]) {
        names.set(user.id, user.name ?? user.phone ?? user.id.slice(0, 6));
      }
    }
  }

  return rows
    .map((row) => ({
      ...row,
      user: row.userId ? names.get(row.userId) ?? '—' : '—',
      userPhone: row.userId ? phones.get(row.userId) ?? '' : '',
      provider: (() => {
        const captain = row.detail.captain_id ?? row.detail.carrier_id;
        return typeof captain === 'string' ? names.get(captain) ?? '—' : '—';
      })(),
    }))
    .sort((a, b) => new Date(b.created_at).getTime() - new Date(a.created_at).getTime());
};

/** The people this order belongs to: the customer, and the courier once one is on it. */
const orderPeople = (row: OrderRow): SupportPerson[] => {
  const people: SupportPerson[] = [];
  if (row.userId) people.push({ id: row.userId, name: row.user, party: 'customer' });
  const courier = row.detail.captain_id ?? row.detail.carrier_id;
  if (typeof courier === 'string') {
    people.push({ id: courier, name: row.provider, party: 'courier' });
  }
  return people;
};

/**
 * The parties of this order, for the chat between them. A grocery or school
 * order has no courier recorded, so it has one party and no conversation.
 */
const orderParties = (
  row: OrderRow,
): { id: string; role: 'customer' | 'cook' | 'courier'; label: string }[] => {
  const parties: { id: string; role: 'customer' | 'cook' | 'courier'; label: string }[] = [];
  if (row.userId) parties.push({ id: row.userId, role: 'customer', label: row.user });
  const courier = row.detail.captain_id ?? row.detail.carrier_id;
  if (typeof courier === 'string') {
    parties.push({ id: courier, role: 'courier', label: row.provider });
  }
  return parties;
};

export default function OrdersPage() {
  const toast = useToast();
  const serviceNames = useServiceNames();
  const [tab, setTab] = useState<'active' | 'completed' | 'cancelled'>('active');
  const [kind, setKind] = useState<'all' | Kind>('all');
  const [range, setRange] = useState<Range>('week');
  const [customFrom, setCustomFrom] = useState(isoDay(new Date(Date.now() - 7 * 86400000)));
  const [customTo, setCustomTo] = useState(isoDay(new Date()));
  const [detail, setDetail] = useState<OrderRow | null>(null);
  const [flash, setFlash] = useState<string[]>([]);
  const knownIds = useRef<Set<string>>(new Set());

  // Memoised: recomputing `now` on every render would change the ISO bounds by a
  // few milliseconds and make `useAsync` refetch in a loop.
  const bounds = useMemo(
    () => rangeBounds(range, customFrom, customTo),
    [range, customFrom, customTo],
  );
  const fromIso = bounds.from.toISOString();
  const toIso = bounds.to.toISOString();

  const { data, loading, error, reload, setData } = useAsync(() => loadOrders(fromIso, toIso), [fromIso, toIso]);

  // How short a reason may be, and which orders the database marks as carrying
  // abusive words: both are the panel's rows, and the match happens in SQL so
  // the rule has one home. The list only asks which of these orders are marked.
  const { data: moderationRules } = useAsync(async () => {
    const sb = requireClient();
    const { data: row } = await sb
      .from('app_settings')
      .select('value')
      .eq('key', 'order_moderation_reason_min_chars')
      .maybeSingle();
    const min = Number((row as { value: unknown } | null)?.value ?? 4);
    return { min: Number.isFinite(min) && min > 0 ? min : 4 };
  }, []);

  // One id list per kind, because each kind's notes live in its own table.
  const idsByKind = useMemo(() => {
    const grouped: Record<string, string[]> = {};
    for (const row of data ?? []) {
      (grouped[row.kind] ??= []).push(row.id);
    }
    return grouped;
  }, [data]);
  const idsKey = useMemo(() => JSON.stringify(idsByKind), [idsByKind]);
  const { data: abusiveIds } = useAsync(async () => {
    const sb = requireClient();
    const marked = new Set<string>();
    for (const [kind, ids] of Object.entries(idsByKind)) {
      if (ids.length === 0) continue;
      const { data: result } = await sb.rpc('abusive_order_ids', { p_kind: kind, p_ids: ids });
      if (Array.isArray(result)) for (const id of result as string[]) marked.add(id);
    }
    return marked;
  }, [idsKey]);

  const abusive = (row: OrderRow): boolean => abusiveIds?.has(row.id) ?? false;

  // «رفض» and «إلغاء» are one row state and two words. The word comes from the
  // move that was recorded, so an order refused before anyone took it reads
  // «مرفوض» and one stopped after it started reads «ملغي».
  const { data: outcomes } = useAsync(async () => {
    const ids = Object.values(idsByKind).flat();
    if (ids.length === 0) return new Map<string, string>();
    const sb = requireClient();
    const { data: rows } = await sb
      .from('order_moderation_actions')
      .select('order_kind, order_id, action, created_at')
      .in('order_id', ids)
      .order('created_at', { ascending: false });
    const latest = new Map<string, string>();
    for (const row of (rows ?? []) as { order_kind: string; order_id: string; action: string }[]) {
      const key = `${row.order_kind}:${row.order_id}`;
      if (!latest.has(key)) latest.set(key, row.action);
    }
    return latest;
  }, [idsKey]);

  const statusWord = (row: OrderRow): StatusView => {
    const base = statusOf(row.status);
    if (row.status.toLowerCase() === 'cancelled' && outcomes?.get(`${row.kind}:${row.id}`) === 'reject') {
      return { label: 'مرفوض', tone: 'danger' };
    }
    return base;
  };

  const rows = useMemo(() => data ?? [], [data]);

  const filtered = useMemo(
    () =>
      rows.filter((row) => {
        if (bucket(row.status) !== tab) return false;
        if (kind !== 'all' && row.kind !== kind) return false;
        return true;
      }),
    [rows, tab, kind],
  );

  useEffect(() => {
    const sb = requireClient();
    const channel = sb
      .channel('orders-live')
      .on('postgres_changes', { event: '*', schema: 'public', table: 'requests' }, () => reload())
      .on('postgres_changes', { event: '*', schema: 'public', table: 'shipments' }, () => reload())
      .on('postgres_changes', { event: '*', schema: 'public', table: 'grocery_orders' }, () => reload())
      .on('postgres_changes', { event: '*', schema: 'public', table: 'trips' }, () => reload())
      .subscribe();
    return () => {
      void sb.removeChannel(channel);
    };
  }, [reload]);

  useEffect(() => {
    if (rows.length === 0) return;
    const incoming = rows.filter((row) => !knownIds.current.has(row.id)).map((row) => row.id);
    for (const row of rows) knownIds.current.add(row.id);
    if (incoming.length > 0) {
      setFlash(incoming);
      const timer = window.setTimeout(() => setFlash([]), 2400);
      return () => window.clearTimeout(timer);
    }
    return undefined;
  }, [rows]);

  const counts = useMemo(
    () => ({
      active: rows.filter((row) => bucket(row.status) === 'active').length,
      completed: rows.filter((row) => bucket(row.status) === 'completed').length,
      cancelled: rows.filter((row) => bucket(row.status) === 'cancelled').length,
    }),
    [rows],
  );

  const [moderation, setModeration] = useState<{
    row: OrderRow;
    action: 'reject' | 'cancel' | 'send_back';
    reason: string;
    blame: 'customer' | 'captain' | 'kitchen' | 'none';
  } | null>(null);
  const [moderationBusy, setModerationBusy] = useState(false);
  const moderationMin = moderationRules?.min ?? 4;

  /**
   * The three moves, through one function. Refuse is the move before anybody
   * took the order, cancel is the move after, and send-back pauses it with a
   * reason the customer reads. The database decides which is allowed and writes
   * the money; the panel only says what it wrote.
   */
  const moderate = async () => {
    if (!moderation) return;
    const reason = moderation.reason.trim();
    if (reason.length < moderationMin) {
      toast.error(`السبب لازم يكون ${moderationMin} حروف على الأقل — السبب بيوصل للعميل.`);
      return;
    }
    const sb = requireClient();
    setModerationBusy(true);
    try {
      const { data: result, error: rpcError } = await sb.rpc('admin_moderate_order', {
        p_kind: moderation.row.kind,
        p_order_id: moderation.row.id,
        p_action: moderation.action,
        p_reason: reason,
        p_blamed_party: moderation.blame,
      });
      if (rpcError) throw new Error(rpcError.message);
      const after = String((result as { status?: string } | null)?.status ?? 'cancelled');
      // The row renders the status that was written, then the reload reconciles.
      setData((current) =>
        current
          ? current.map((row) =>
              row.id === moderation.row.id && row.kind === moderation.row.kind
                ? { ...row, status: after }
                : row,
            )
          : current,
      );
      setDetail((current) =>
        current && current.id === moderation.row.id && current.kind === moderation.row.kind
          ? { ...current, status: after }
          : current,
      );
      toast.success(
        moderation.action === 'send_back'
          ? 'الطلب رجع للتعديل، والعميل اتبعتله السبب'
          : moderation.action === 'reject'
            ? 'الطلب اترفض'
            : 'الطلب اتلغى',
      );
      setModeration(null);
      reload();
    } catch (err) {
      toast.error(errorText(err));
    } finally {
      setModerationBusy(false);
    }
  };

  const refund = async (row: OrderRow) => {
    const sb = requireClient();
    if (!row.userId) {
      toast.error('لا يمكن تسجيل استرداد بلا حساب مرتبط.');
      return;
    }
    const { error: insertError } = await sb.from('transactions').insert({
      user_id: row.userId,
      type: 'refund',
      amount: row.total,
      status: 'pending',
      note: `استرداد ${orderKindLabel(row.kind, serviceNames)} ${row.id.slice(0, 8)} — بانتظار الاعتماد المالي`,
    });
    if (insertError) {
      toast.error(`تعذّر تسجيل الاسترداد: ${insertError.message}`);
      return;
    }
    toast.success(`سُجّل استرداد ${money(row.total)} بانتظار اعتماد المالية`);
  };

  const timeline = (row: OrderRow) => {
    const detailMap = row.detail as Record<string, unknown>;
    const trip = (detailMap.trip ?? null) as Record<string, unknown> | null;
    const entries: { label: string; value: string | null }[] = [
      { label: 'الإنشاء', value: row.created_at },
      { label: 'القبول', value: (trip?.accepted_at as string) ?? null },
      { label: 'البدء', value: (detailMap.started_at as string) ?? null },
      { label: 'الإكمال', value: (trip?.completed_at as string) ?? (detailMap.paid_at as string) ?? null },
      { label: 'الإلغاء', value: (detailMap.cancel_reason as string) ?? null },
    ];
    return entries.filter((entry) => entry.value);
  };

  return (
    <>
      <PageHeader
        title="الطلبات المباشرة"
        actions={
          <button type="button" className={ghostCls} onClick={reload}>
            تحديث
          </button>
        }
      />

      <details className="screen-hint">
        <summary>إيه اللي بتشوفه هنا؟</summary>
        <p>
          كل الطلبات في شاشة واحدة: الرحلات، الشحنات، محلك وفواتير المدارس. تتحدّث تلقائيًا عند أي تغيير.
        </p>
      </details>

      {error ? <div className="mb-4"><ErrorState message={error} onRetry={reload} /></div> : null}

      <div className="list-head">
        <p className="list-count">
          {filtered.length} طلب معروض من {rows.length} في الفترة المحددة
        </p>
        <div className="filter-bar">
          <div role="tablist" className="tabs">
            {([
              ['active', 'جارية'],
              ['completed', 'مكتملة'],
              ['cancelled', 'ملغاة'],
            ] as const).map(([id, label]) => (
              <button
                key={id}
                role="tab"
                type="button"
                aria-selected={tab === id}
                onClick={() => setTab(id)}
                className={cx('tab', tab === id && 'is-active')}
              >
                {label}
                <span className="tab-count">({counts[id]})</span>
              </button>
            ))}
          </div>
          <div className="filter-picks">
            <label className="visually-hidden" htmlFor="orders-kind">نوع الخدمة</label>
            <select
              id="orders-kind"
              className={cx(inputCls, 'filter-pick')}
              value={kind}
              onChange={(event) => setKind(event.target.value as 'all' | Kind)}
            >
                <option value="all">كل الأنواع</option>
                <option value="ride">مشوار</option>
                <option value="shipment">شحنة</option>
                <option value="grocery">محلك</option>
                <option value="school">مدرسة</option>
            </select>
            <label className="visually-hidden" htmlFor="orders-range">الفترة</label>
            <select
              id="orders-range"
              className={cx(inputCls, 'filter-pick')}
              value={range}
              onChange={(event) => setRange(event.target.value as Range)}
            >
                <option value="today">اليوم</option>
                <option value="week">٧ أيام</option>
                <option value="month">٣٠ يومًا</option>
                <option value="custom">مخصّصة</option>
            </select>
            {range === 'custom' ? (
              <>
                <label className="visually-hidden" htmlFor="orders-from">من</label>
                  <input
                    id="orders-from"
                    className={cx(inputCls, 'filter-pick')}
                    type="date"
                    dir="ltr"
                    value={customFrom}
                    onChange={(event) => setCustomFrom(event.target.value)}
                  />
                <label className="visually-hidden" htmlFor="orders-to">إلى</label>
                  <input
                    id="orders-to"
                    className={cx(inputCls, 'filter-pick')}
                    type="date"
                    dir="ltr"
                    value={customTo}
                    onChange={(event) => setCustomTo(event.target.value)}
                  />
              </>
            ) : null}
          </div>
        </div>
      </div>

        {loading ? (
          <SkeletonTable rows={6} cols={6} />
        ) : filtered.length === 0 ? (
          <EmptyState
            icon="🧾"
            title="لا طلبات في هذا التبويب"
            message="جرّب توسيع الفترة أو تغيير نوع الخدمة."
          />
        ) : (
          <>
            <div className="hidden md:block">
              <table className={tableCls}>
                <thead>
                  <tr className="border-b border-line">
                    <th className={thCls}>المعرّف</th>
                    <th className={thCls}>النوع</th>
                    <th className={thCls}>المستخدم</th>
                    <th className={thCls}>الكابتن/المزوّد</th>
                    <th className={thCls}>الحالة</th>
                    <th className={thCls}>كلام الطلب</th>
                    <th className={thCls}>الإجمالي</th>
                    <th className={thCls}>التاريخ</th>
                    <th className={thCls} />
                  </tr>
                </thead>
                <tbody>
                  {filtered.map((row) => (
                    <tr
                      key={`${row.kind}-${row.id}`}
                      className={cx('border-b border-line/60', flash.includes(row.id) && 'row-new')}
                    >
                      <td className={cx(tdCls, 'font-mono text-2xs text-muted')}>{row.id.slice(0, 8)}</td>
                      <td className={tdCls}>
                        <Badge tone={KIND_TONE[row.kind]}>{orderKindLabel(row.kind, serviceNames)}</Badge>
                      </td>
                      <td className={tdCls}>{row.user}</td>
                      <td className={tdCls}>{row.provider}</td>
                      <td className={tdCls}>
                        <Badge tone={statusWord(row).tone}>{statusWord(row).label}</Badge>
                      </td>
                      <td className={cx(tdCls, 'max-w-[16rem] text-2xs')}>
                        {row.notes ? (
                          <span className="flex flex-col gap-1">
                            <span className={cx('line-clamp-2', abusive(row) ? 'text-danger' : 'text-muted')}>
                              {row.notes}
                            </span>
                            {abusive(row) ? <Badge tone="danger">كلام مسيئ</Badge> : null}
                          </span>
                        ) : (
                          <span className="text-muted">—</span>
                        )}
                      </td>
                      <td className={cx(tdCls, 'whitespace-nowrap')}>{money(row.total)}</td>
                      <td className={cx(tdCls, 'whitespace-nowrap text-2xs text-muted')}>
                        {dateTime(row.created_at)}
                      </td>
                      <td className={tdCls}>
                        <button type="button" className={ghostCls} onClick={() => setDetail(row)}>
                          تفاصيل
                        </button>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>

            <ListRows className="md:hidden">
              {filtered.map((row) => (
                <ListRow
                  key={`${row.kind}-${row.id}`}
                  title={row.user}
                  meta={
                    <>
                      {orderKindLabel(row.kind, serviceNames)} · {dateTime(row.created_at)}
                      {row.notes ? (
                        <span className={cx('block', abusive(row) ? 'text-danger' : 'text-muted')}>
                          {abusive(row) ? '⚠ كلام مسيئ: ' : ''}
                          {row.notes}
                        </span>
                      ) : null}
                    </>
                  }
                  amount={money(row.total)}
                  status={<Badge tone={statusWord(row).tone}>{statusWord(row).label}</Badge>}
                  onClick={() => setDetail(row)}
                />
              ))}
            </ListRows>
          </>
        )}

      <Modal
        open={detail != null}
        title={detail ? `${orderKindLabel(detail.kind, serviceNames)} ${detail.id.slice(0, 8)}` : ''}
        onClose={() => setDetail(null)}
        width="max-w-2xl"
      >
        {detail ? (
          <div className="flex flex-col gap-3">
            <div className="grid grid-cols-2 gap-2 text-sm">
              <div>
                <div className="text-2xs text-muted">المستخدم</div>
                <div className="text-ink">{detail.user}</div>
              </div>
              <div>
                <div className="text-2xs text-muted">الحالة</div>
                <div className="text-ink">{statusWord(detail).label}</div>
              </div>
              <div>
                <div className="text-2xs text-muted">الإجمالي</div>
                <div className="text-ink">{money(detail.total)}</div>
              </div>
              <div>
                <div className="text-2xs text-muted">وقت الإنشاء</div>
                <div className="text-ink">{dateTime(detail.created_at)}</div>
              </div>
            </div>

            {typeof detail.detail.pickup_address === 'string' || typeof detail.detail.drop_address === 'string' ? (
              <div className="rounded-md border border-line bg-surface2/60 p-3 text-xs">
                <div className="text-muted">من: <span className="text-ink">{String(detail.detail.pickup_address ?? '—')}</span></div>
                <div className="text-muted">إلى: <span className="text-ink">{String(detail.detail.drop_address ?? '—')}</span></div>
                {typeof detail.detail.pickup_lat === 'number' && typeof detail.detail.pickup_lng === 'number' ? (
                  <a
                    className="mt-1 inline-block text-2xs text-brand hover:underline"
                    href={`https://maps.google.com/?q=${detail.detail.pickup_lat},${detail.detail.pickup_lng}`}
                    target="_blank"
                    rel="noreferrer"
                  >
                    فتح الموقع على الخريطة ↗
                  </a>
                ) : null}
              </div>
            ) : null}

            <div>
              <h3 className="mb-1.5 text-sm font-bold text-ink">الخط الزمني</h3>
              <ul className="m-0 flex list-none flex-col gap-1 p-0 text-xs">
                {timeline(detail).map((entry) => (
                  <li key={entry.label} className="flex justify-between gap-2 border-b border-line/40 py-1">
                    <span className="text-muted">{entry.label}</span>
                    <span className="text-ink">
                      {entry.label === 'الإلغاء' ? String(entry.value) : dateTime(entry.value as string)}
                    </span>
                  </li>
                ))}
              </ul>
            </div>

            <OrderChatPanel
              orderKind={detail.kind as OrderChatKind}
              orderId={detail.id}
              parties={orderParties(detail)}
            />

            <OrderSupportPanel
              orderKind={detail.kind}
              orderId={detail.id}
              people={orderPeople(detail)}
            />

            {detail.notes ? (
              <div className="rounded-lg border border-line p-2 text-sm">
                <div className="text-2xs text-muted">كلام العميل على الطلب</div>
                <p className={cx('m-0', abusive(detail) ? 'text-danger' : 'text-ink')}>{detail.notes}</p>
                {abusive(detail) ? <Badge tone="danger">كلام مسيئ</Badge> : null}
              </div>
            ) : null}

            <div className="flex flex-wrap gap-2">
              {detail.userPhone ? (
                <a className={ghostCls} href={`tel:${detail.userPhone}`}>
                  الاتصال بالمستخدم ({detail.userPhone})
                </a>
              ) : null}
              {!CLOSED_STATUSES.has(detail.status.toLowerCase()) ? (
                <button
                  type="button"
                  className={ghostCls}
                  onClick={() => setModeration({ row: detail, action: 'cancel', reason: '', blame: 'none' })}
                >
                  إجراء على الطلب
                </button>
              ) : null}
              <ConfirmButton
                label="تسجيل استرداد"
                title="تسجيل استرداد"
                message={`سيُسجّل استرداد ${money(detail.total)} في جدول الحركات بحالة «معلّق» حتى تعتمده المالية — لا يُضاف الرصيد تلقائيًا.`}
                tone="primary"
                confirmLabel="تسجيل"
                onConfirm={() => refund(detail)}
              />
            </div>
            <p className="m-0 text-2xs text-muted">
              آخر تحديث للصفحة: {dateTime(new Date().toISOString())} — البث المباشر يعيد التحميل عند أي تغيير على
              requests / shipments / grocery_orders / trips.
            </p>
          </div>
        ) : null}
      </Modal>

      <Modal
        open={moderation != null}
        title="إجراء على الطلب"
        onClose={() => setModeration(null)}
        width="max-w-md"
        footer={
          <>
            <button type="button" className={ghostCls} onClick={() => setModeration(null)}>
              إلغاء
            </button>
            <button type="button" className={btnCls} disabled={moderationBusy} onClick={() => void moderate()}>
              {moderationBusy ? '…' : 'تنفيذ'}
            </button>
          </>
        }
      >
        {moderation ? (
          <>
            <p className="m-0 mb-2 text-sm text-muted">
              الطلب: <strong className="text-ink">{moderation.row.id.slice(0, 8)}</strong> ·{' '}
              {orderKindLabel(moderation.row.kind, serviceNames)} · {moderation.row.user}
            </p>
            {moderation.row.notes ? (
              <p className={cx('m-0 mb-2 text-sm', abusive(moderation.row) ? 'text-danger' : 'text-muted')}>
                كلام العميل: {moderation.row.notes}
              </p>
            ) : null}
            <Field label="الإجراء">
              <select
                className={inputCls}
                value={moderation.action}
                onChange={(event) =>
                  setModeration({ ...moderation, action: event.target.value as 'reject' | 'cancel' | 'send_back' })
                }
              >
                <option value="reject">رفض — قبل ما حد يستلم الطلب</option>
                <option value="cancel">إلغاء — بعد ما الطلب ابتدى</option>
                {moderation.row.kind !== 'school' ? (
                  <option value="send_back">إرجاع للتعديل — يتوقف لحد ما العميل يعدّل</option>
                ) : null}
              </select>
            </Field>
            <Field label="الغلط على مين">
              <select
                className={inputCls}
                value={moderation.blame}
                onChange={(event) =>
                  setModeration({ ...moderation, blame: event.target.value as 'customer' | 'captain' | 'kitchen' | 'none' })
                }
              >
                <option value="none">محدش — المنصة</option>
                <option value="customer">العميل</option>
                <option value="captain">الكابتن</option>
                <option value="kitchen">المطبخ</option>
              </select>
            </Field>
            <Field label="السبب" hint={`السبب بيوصل للعميل، فلازم ${moderationMin} حروف على الأقل.`}>
              <textarea
                className={cx(inputCls, 'min-h-[5rem]')}
                value={moderation.reason}
                onChange={(event) => setModeration({ ...moderation, reason: event.target.value })}
              />
            </Field>
          </>
        ) : null}
      </Modal>
    </>
  );
}
