'use client';

import Link from 'next/link';
import { useState } from 'react';
import { getSupabase } from '@/lib/supabase';
import { dateTime, money } from '@/lib/format';
import { useAsync } from '@/lib/use-async';
import {
  Badge,
  EmptyState,
  ErrorState,
  PageHeader,
  Panel,
  SkeletonTable,
  btnCls,
  ghostCls,
} from '@/components/kit';

type Order = {
  id: string;
  kitchen_id: string;
  status: string;
  subtotal: number;
  delivery_fee: number;
  total: number;
  payment_method: string;
  created_at: string;
  dispatched_at: string | null;
  escalated_at: string | null;
  request_id: string | null;
  address: { details?: string } | null;
};

type Feed = {
  orders: Order[];
  kitchens: { id: string; name: string; area: string }[];
  lastCheck: string | null;
  timeoutMinutes: number;
};

const DISPATCHABLE = ['pending', 'accepted', 'preparing'];

/** Status → Arabic and tone. The two dispatch states are the ones that matter. */
const STATUS: Record<string, { label: string; tone: 'info' | 'ok' | 'warn' | 'danger' | 'neutral' }> = {
  pending: { label: 'جديد', tone: 'info' },
  accepted: { label: 'المطبخ وافق', tone: 'info' },
  preparing: { label: 'بيتجهّز', tone: 'info' },
  dispatching: { label: 'في مزاد الكباتن', tone: 'warn' },
  dispatch_stalled: { label: 'مستني كابتن — اتأخر', tone: 'danger' },
  on_the_way: { label: 'في الطريق', tone: 'ok' },
  delivered: { label: 'تم التسليم', tone: 'ok' },
  cancelled: { label: 'ملغي', tone: 'neutral' },
  rejected: { label: 'مرفوض', tone: 'neutral' },
};

const minutesSince = (iso: string | null): number =>
  iso ? Math.max(0, Math.round((Date.now() - new Date(iso).getTime()) / 60000)) : 0;

/**
 * Kitchen orders and the one button that puts one in front of the captains.
 *
 * The operator presses it on the kitchen's behalf: there is no cook-facing app
 * yet. It calls `dispatch_kitchen_order`, which creates the `requests` row the
 * ride auction already runs on, so a captain sees a kitchen delivery in the same
 * place as a ride.
 *
 * The heartbeat at the top is the escalation's honesty: `escalate_stale_kitchen_dispatches()`
 * runs every minute and writes a row even when it finds nothing, so a timestamp
 * that has stopped moving means the clock is dead — and the escalation with it.
 * The page also shows each dispatch's age, which is a display and not the safety
 * net: it only helps somebody who is already looking.
 */
export default function KitchenOrdersPage() {
  const [message, setMessage] = useState<{ tone: 'ok' | 'error'; text: string } | null>(null);
  const [busy, setBusy] = useState<string | null>(null);

  const feed = useAsync<Feed>(async () => {
    const sb = getSupabase();
    if (!sb) throw new Error('لم يتم ضبط اتصال قاعدة البيانات.');

    const [orders, kitchens, checks, setting] = await Promise.all([
      sb
        .from('kitchen_orders')
        .select(
          'id, kitchen_id, status, subtotal, delivery_fee, total, payment_method, created_at, dispatched_at, escalated_at, request_id, address',
        )
        .order('created_at', { ascending: false })
        .limit(200),
      sb.from('kitchens').select('id, name, area'),
      sb
        .from('kitchen_dispatch_checks')
        .select('ran_at')
        .order('ran_at', { ascending: false })
        .limit(1),
      sb.from('app_settings').select('value').eq('key', 'kitchen_dispatch_timeout_minutes').maybeSingle(),
    ]);

    if (orders.error) throw orders.error;
    if (kitchens.error) throw kitchens.error;

    const timeout = Number((setting.data?.value as { minutes?: number } | null)?.minutes ?? 5);
    return {
      orders: (orders.data ?? []) as Order[],
      kitchens: (kitchens.data ?? []) as { id: string; name: string; area: string }[],
      // A missing or empty check table is not an error: it means the job has
      // never run, which the heartbeat is supposed to make obvious.
      lastCheck: ((checks.data ?? [])[0] as { ran_at?: string } | undefined)?.ran_at ?? null,
      timeoutMinutes: timeout,
    };
  });

  const orders = feed.data?.orders ?? [];
  const kitchens = feed.data?.kitchens ?? [];
  const timeout = feed.data?.timeoutMinutes ?? 5;
  const lastCheck = feed.data?.lastCheck ?? null;
  const checkAge = minutesSince(lastCheck);
  // Three intervals of silence is dead, not slow: the job runs every minute.
  const checkIsStale = lastCheck === null || checkAge > Math.max(5, timeout);

  const kitchenName = (id: string) => kitchens.find((k) => k.id === id)?.name ?? '—';
  const kitchenArea = (id: string) => kitchens.find((k) => k.id === id)?.area ?? '—';

  const dispatch = async (order: Order) => {
    const sb = getSupabase();
    if (!sb) return;
    setBusy(order.id);
    const { data, error } = await sb.rpc('dispatch_kitchen_order', { p_order_id: order.id });
    setBusy(null);
    if (error) {
      setMessage({ tone: 'error', text: `تعذّر إنشاء طلب التوصيل: ${error.message}` });
      return;
    }
    const result = (data ?? {}) as { error?: string };
    if (result.error === 'missing_pickup_point') {
      setMessage({
        tone: 'error',
        text: 'المطبخ ده ملوش نقطة على الخريطة. ضيفها من صفحة المطابخ (اللينك أو الإحداثيات) وبعدها ابعت الطلب.',
      });
      return;
    }
    if (result.error) {
      setMessage({ tone: 'error', text: `تعذّر إنشاء طلب التوصيل: ${result.error}` });
      return;
    }
    setMessage({ tone: 'ok', text: 'الطلب بقى قدام الكباتن. لو محدش رد، الإدارة هتتنبّه بعد المهلة.' });
    feed.reload();
  };

  return (
    <>
      <PageHeader
        title="طلبات المطابخ"
        subtitle="كل طلب أكل، وحالته، والزر الوحيد اللي بيحطّه قدام الكباتن."
        actions={
          <Link href="/kitchens" className={ghostCls}>
            ← المطابخ
          </Link>
        }
        meta={
          <span
            data-testid="dispatch-heartbeat"
            style={{
              color: checkIsStale ? 'var(--danger)' : 'var(--muted)',
              fontWeight: checkIsStale ? 700 : 400,
              fontSize: 'var(--fs-xs)',
            }}
          >
            {lastCheck === null
              ? 'فحص التأخير لم يعمل ولا مرة — التنبيهات متوقفة'
              : `آخر فحص للتأخير قبل ${checkAge} دقيقة${checkIsStale ? ' — الفحص متوقف' : ''}`}
          </span>
        }
      />

      {message ? (
        <div className={`alert ${message.tone === 'ok' ? 'ok' : 'error'}`}>{message.text}</div>
      ) : null}

      {feed.loading ? <SkeletonTable rows={5} cols={6} /> : null}
      {feed.error ? <ErrorState message={feed.error} onRetry={feed.reload} /> : null}

      {!feed.loading && !feed.error ? (
        <Panel
          title={`الطلبات (${orders.length})`}
          description={`مهلة التنبيه ${timeout} دقيقة — تتغيّر من إعدادات التطبيق.`}
        >
          {orders.length === 0 ? (
            <EmptyState
              title="مفيش طلبات لسه"
              message="أول ما حد يطلب أكل، الطلب يظهر هنا وحالته تتحرك من نفس الصفحة."
              icon="🧾"
            />
          ) : (
            <div className="table-wrap">
            <table className="table">
              <thead>
                <tr>
                  <th>الطلب</th>
                  <th>المطبخ</th>
                  <th>المنطقة</th>
                  <th>الإجمالي</th>
                  <th>التوصيل</th>
                  <th>الدفع</th>
                  <th>الحالة</th>
                  <th>من إمتى</th>
                  <th />
                </tr>
              </thead>
              <tbody>
                {orders.map((order) => {
                  const status = STATUS[order.status] ?? { label: order.status, tone: 'neutral' as const };
                  const dispatched = order.dispatched_at ? minutesSince(order.dispatched_at) : null;
                  const canDispatch = DISPATCHABLE.includes(order.status) && !order.request_id;
                  return (
                    <tr key={order.id}>
                      <td dir="ltr" style={{ fontSize: 'var(--fs-xs)' }}>
                        {order.id.slice(0, 8)}
                      </td>
                      <td>{kitchenName(order.kitchen_id)}</td>
                      <td>{kitchenArea(order.kitchen_id)}</td>
                      <td>{money(order.total)}</td>
                      <td>{money(order.delivery_fee)}</td>
                      <td>{order.payment_method === 'cash' ? 'كاش' : order.payment_method}</td>
                      <td>
                        <Badge tone={status.tone}>{status.label}</Badge>
                      </td>
                      <td style={{ whiteSpace: 'nowrap' }}>
                        {dispatched === null ? dateTime(order.created_at) : `${dispatched} دقيقة`}
                      </td>
                      <td>
                        {canDispatch ? (
                          <button
                            type="button"
                            className={btnCls}
                            disabled={busy === order.id}
                            onClick={() => void dispatch(order)}
                          >
                            {busy === order.id ? '…' : 'إنشاء طلب توصيل'}
                          </button>
                        ) : order.status === 'dispatching' ? (
                          <span style={{ color: 'var(--muted)', fontSize: 'var(--fs-xs)' }}>
                            قدام الكباتن{dispatched !== null ? ` من ${dispatched} دقيقة` : ''}
                          </span>
                        ) : order.status === 'dispatch_stalled' ? (
                          <span style={{ color: 'var(--danger)', fontSize: 'var(--fs-xs)' }}>
                            الإدارة اتنبّهت
                            {order.escalated_at ? ` قبل ${minutesSince(order.escalated_at)} دقيقة` : ''}
                          </span>
                        ) : (
                          <span style={{ color: 'var(--muted)' }}>—</span>
                        )}
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
            </div>
          )}
        </Panel>
      ) : null}

      <Panel title="إزاي بيشتغل">
        <ul style={{ margin: 0, paddingInlineStart: 18, fontSize: 'var(--fs-sm)', lineHeight: 1.9 }}>
          <li>المطبخ يجهّز، وبعدها انت بتدوس «إنشاء طلب توصيل» — مش العميل.</li>
          <li>الطلب بيدخل مزاد الكباتن اللي الرحلات شغالة عليه، ورسوم التوصيل بتتحسب للكابتن.</li>
          <li>
            لو محدش قبل بعد {timeout} دقيقة، التنبيه بيوصل لموبايلك تلقائيًا، والطلب بيتعلّم هنا
            بالأحمر.
          </li>
          <li>
            الفحص بيشتغل كل دقيقة. لو السطر اللي فوق لونه أحمر، معناها إن الفحص نفسه واقف — وقتها
            مفيش تنبيهات.
          </li>
        </ul>
      </Panel>
    </>
  );
}
