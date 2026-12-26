'use client';

import { useCallback, useEffect, useState } from 'react';
import { getSupabase } from '@/lib/supabase';
import { Badge, Empty, Loading, Notice, PageHead, date } from '@/components/ui';

/**
 * Orders whose money is stopped, and the ruling that moves it.
 *
 * Item 99 of the agreement list: one screen with every order that needs an
 * intervention, sorted by how long it has waited. Items 101 and 102: the admin
 * rules, and closing the dispute moves money rather than only changing a state.
 *
 * Nothing here computes a share. The four buttons name a cause; the settlement
 * function (20270355) decides every number, writes them into the same row as the
 * cause, and returns them so this page prints what actually moved instead of
 * claiming success.
 */

type Fault = {
  order_id: string;
  cause: string;
  status: 'held' | 'settled';
  reported_at: string;
  note: string | null;
  customer_total: number;
  collected: number;
  charged_party: string | null;
  charged_amount: number;
  refunded_to_customer: number;
  paid_to_kitchen: number;
  paid_to_courier: number;
  commission_kept: number;
};

type OrderRow = {
  id: string;
  reference: string | null;
  user_id: string;
  kitchen_id: string;
  total: number;
  status: string;
};

type Person = { id: string; name: string | null; phone: string | null };
type Kitchen = { id: string; name: string | null };

const CAUSES: Array<{ key: string; label: string }> = [
  { key: 'courier', label: 'الغلط من المندوب' },
  { key: 'kitchen', label: 'الغلط من المطبخ' },
  { key: 'customer', label: 'الغلط من العميل' },
  { key: 'none', label: 'محدش غلطان' },
];

const CAUSE_LABEL: Record<string, string> = {
  courier: 'المندوب',
  kitchen: 'المطبخ',
  customer: 'العميل',
  none: 'محدش',
  undecided: 'لسه',
};

function waited(since: string): string {
  const ms = Date.now() - new Date(since).getTime();
  const minutes = Math.max(0, Math.floor(ms / 60000));
  if (minutes < 60) return `${minutes} دقيقة`;
  const hours = Math.floor(minutes / 60);
  if (hours < 24) return `${hours} ساعة`;
  return `${Math.floor(hours / 24)} يوم`;
}

export default function KitchenDisputesPage() {
  const [held, setHeld] = useState<Array<Fault & { order?: OrderRow }>>([]);
  const [settled, setSettled] = useState<Fault[]>([]);
  const [people, setPeople] = useState<Record<string, Person>>({});
  const [kitchens, setKitchens] = useState<Record<string, Kitchen>>({});
  const [loading, setLoading] = useState(true);
  const [busy, setBusy] = useState<string | null>(null);
  const [message, setMessage] = useState<{ tone: 'ok' | 'error'; text: string } | null>(null);

  const load = useCallback(async () => {
    const sb = getSupabase();
    if (!sb) return;
    setLoading(true);

    const { data: faults, error } = await sb
      .from('kitchen_order_faults')
      .select('order_id, cause, status, reported_at, note, customer_total, collected, charged_party, charged_amount, refunded_to_customer, paid_to_kitchen, paid_to_courier, commission_kept')
      .order('reported_at', { ascending: true })
      .limit(200);

    if (error) {
      setMessage({ tone: 'error', text: 'تعذّر تحميل الطلبات الموقوفة.' });
      setLoading(false);
      return;
    }

    const all = (faults ?? []) as Fault[];
    const open = all.filter((f) => f.status === 'held');
    setSettled(all.filter((f) => f.status === 'settled').slice(-20).reverse());

    const ids = open.map((f) => f.order_id);
    if (!ids.length) {
      setHeld([]);
      setLoading(false);
      return;
    }

    const { data: orders } = await sb
      .from('kitchen_orders')
      .select('id, reference, user_id, kitchen_id, total, status')
      .in('id', ids);
    const byId: Record<string, OrderRow> = {};
    for (const row of (orders ?? []) as OrderRow[]) byId[row.id] = row;
    setHeld(open.map((f) => ({ ...f, order: byId[f.order_id] })));

    const userIds = Array.from(new Set(((orders ?? []) as OrderRow[]).map((o) => o.user_id)));
    const kitchenIds = Array.from(new Set(((orders ?? []) as OrderRow[]).map((o) => o.kitchen_id)));
    if (userIds.length) {
      const { data: users } = await sb.from('users').select('id, name, phone').in('id', userIds);
      const map: Record<string, Person> = {};
      for (const u of (users ?? []) as Person[]) map[u.id] = u;
      setPeople(map);
    }
    if (kitchenIds.length) {
      const { data: ks } = await sb.from('kitchens').select('id, name').in('id', kitchenIds);
      const map: Record<string, Kitchen> = {};
      for (const k of (ks ?? []) as Kitchen[]) map[k.id] = k;
      setKitchens(map);
    }
    setLoading(false);
  }, []);

  useEffect(() => {
    load();
  }, [load]);

  const settle = async (orderId: string, cause: string) => {
    const sb = getSupabase();
    if (!sb) return;
    setBusy(orderId);
    setMessage(null);
    const { data, error } = await sb.rpc('admin_settle_kitchen_order', {
      p_order_id: orderId,
      p_cause: cause,
    });
    setBusy(null);
    if (error) {
      // The function refuses rather than guessing: not_held, already_settled,
      // no_courier_on_order. Each one means this page was stale or the order is
      // not what it looked like, so the answer is a reload and a sentence.
      setMessage({ tone: 'error', text: `مرفوض: ${error.message}` });
      load();
      return;
    }
    const result = (data ?? {}) as Record<string, number | string>;
    setMessage({
      tone: 'ok',
      text:
        `اتحكم: الغلط من ${CAUSE_LABEL[String(result.cause)] ?? '—'} · ` +
        `رجع للعميل ${result.refunded_to_customer ?? 0} · ` +
        `للمطبخ ${result.paid_to_kitchen ?? 0} · ` +
        `للمندوب ${result.paid_to_courier ?? 0} · ` +
        `عمولة ${result.commission_kept ?? 0}`,
    });
    load();
  };

  return (
    <>
      <PageHead
        title="طلبات محتاجة تدخل"
        subtitle="الفلوس متوقفة لحد ما تحدد السبب. الحكم بيمشي الفلوس مرة واحدة، ومفيش نسب ثابتة."
      />

      {message && <Notice tone={message.tone}>{message.text}</Notice>}

      {loading ? (
        <Loading />
      ) : held.length === 0 ? (
        <Empty title="مفيش طلبات موقوفة" hint="أي طلب فيه مشكلة هيظهر هنا لحد ما يتحكم فيه." />
      ) : (
        <div className="stack">
          {held.map((fault) => (
            <div className="card" key={fault.order_id}>
              <div className="row">
                <strong>{fault.order?.reference ?? fault.order_id.slice(0, 8)}</strong>
                <Badge tone="warn">مستني {waited(fault.reported_at)}</Badge>
                <span className="muted">
                  {kitchens[fault.order?.kitchen_id ?? '']?.name ?? 'مطبخ'} ·{' '}
                  {people[fault.order?.user_id ?? '']?.name ?? 'عميل'}
                </span>
                <span className="muted">الإجمالي {fault.order?.total ?? 0}</span>
                <span className="muted">اتحصّل {fault.collected ?? 0}</span>
              </div>
              {fault.note && <p className="muted">{fault.note}</p>}
              <div className="row">
                {CAUSES.map((cause) => (
                  <button
                    key={cause.key}
                    className="btn"
                    disabled={busy === fault.order_id}
                    onClick={() => settle(fault.order_id, cause.key)}
                  >
                    {cause.label}
                  </button>
                ))}
              </div>
            </div>
          ))}
        </div>
      )}

      {settled.length > 0 && (
        <>
          <h2>آخر الأحكام</h2>
          <div className="stack">
            {settled.map((fault) => (
              <div className="card" key={`s-${fault.order_id}`}>
                <div className="row">
                  <strong>{fault.order_id.slice(0, 8)}</strong>
                  <Badge>{CAUSE_LABEL[fault.cause] ?? fault.cause}</Badge>
                  <span className="muted">رجع {fault.refunded_to_customer}</span>
                  <span className="muted">مطبخ {fault.paid_to_kitchen}</span>
                  <span className="muted">مندوب {fault.paid_to_courier}</span>
                  <span className="muted">{date(fault.reported_at)}</span>
                </div>
              </div>
            ))}
          </div>
        </>
      )}
    </>
  );
}
