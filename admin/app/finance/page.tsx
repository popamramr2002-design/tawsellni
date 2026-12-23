'use client';

import { useCallback, useEffect, useMemo, useState } from 'react';
import { getSupabase } from '@/lib/supabase';
import { Empty, Notice, PageHead, Stat, date, money } from '@/components/ui';

type Trip = {
  id: string;
  captain_id: string;
  final_price: number | null;
  commission_rate: number;
  commission_amount: number | null;
  completed_at: string | null;
  accepted_at: string;
};

type Captain = { id: string; name: string | null; phone: string | null };

export default function FinancePage() {
  const [month, setMonth] = useState(() => new Date().toISOString().slice(0, 7));
  const [trips, setTrips] = useState<Trip[]>([]);
  const [captains, setCaptains] = useState<Record<string, Captain>>({});
  const [loading, setLoading] = useState(true);
  const [message, setMessage] = useState<string | null>(null);

  const load = useCallback(async () => {
    const sb = getSupabase();
    if (!sb) return;
    setLoading(true);
    const from = new Date(`${month}-01T00:00:00Z`);
    const to = new Date(from);
    to.setMonth(to.getMonth() + 1);

    const { data, error } = await sb
      .from('trips')
      .select('id, captain_id, final_price, commission_rate, commission_amount, completed_at, accepted_at')
      .gte('accepted_at', from.toISOString())
      .lt('accepted_at', to.toISOString())
      .order('accepted_at', { ascending: false })
      .limit(500);

    if (error) {
      setMessage('تعذّر تحميل تقرير الشهر.');
      setLoading(false);
      return;
    }
    const rows = (data ?? []) as Trip[];
    setTrips(rows);
    const ids = Array.from(new Set(rows.map((t) => t.captain_id)));
    if (ids.length) {
      const { data: users } = await sb.from('users').select('id, name, phone').in('id', ids);
      const map: Record<string, Captain> = {};
      for (const u of users ?? []) map[u.id] = u as Captain;
      setCaptains(map);
    }
    setMessage(null);
    setLoading(false);
  }, [month]);

  useEffect(() => {
    void load();
  }, [load]);

  const totals = useMemo(() => {
    const completed = trips.filter((t) => t.completed_at !== null);
    const gross = completed.reduce((s, t) => s + Number(t.final_price ?? 0), 0);
    const commission = completed.reduce((s, t) => s + Number(t.commission_amount ?? 0), 0);
    return { count: completed.length, gross, commission, net: gross - commission };
  }, [trips]);

  const byCaptain = useMemo(() => {
    const map = new Map<string, { trips: number; gross: number; commission: number }>();
    for (const trip of trips.filter((t) => t.completed_at !== null)) {
      const entry = map.get(trip.captain_id) ?? { trips: 0, gross: 0, commission: 0 };
      entry.trips += 1;
      entry.gross += Number(trip.final_price ?? 0);
      entry.commission += Number(trip.commission_amount ?? 0);
      map.set(trip.captain_id, entry);
    }
    return Array.from(map.entries()).sort((a, b) => b[1].gross - a[1].gross);
  }, [trips]);

  return (
    <>
      <PageHead
        title="التقارير المالية"
        subtitle="العمولات المحصّلة وأرباح الكباتن لكل شهر — تُحسب لحظة إتمام الرحلة."
      />
      {message ? <Notice tone="error">{message}</Notice> : null}
      <div className="row" style={{ marginBottom: 14 }}>
        <div className="field" style={{ marginBottom: 0, width: 200 }}>
          <label>الشهر</label>
          <input type="month" value={month} onChange={(e) => setMonth(e.target.value)} />
        </div>
        <div className="spacer" />
        <button className="ghost" onClick={() => void load()}>
          تحديث
        </button>
      </div>

      <div className="grid stats">
        <Stat label="رحلات مكتملة" value={loading ? '…' : totals.count} />
        <Stat label="إجمالي التحصيل" value={money(totals.gross)} />
        <Stat label="عمولة المنصة" value={money(totals.commission)} />
        <Stat label="صافي أرباح الكباتن" value={money(totals.net)} />
      </div>

      <div className="card" style={{ marginTop: 14 }}>
        <h3>الأرباح حسب الكابتن</h3>
        {byCaptain.length === 0 ? (
          <Empty>لا توجد رحلات مكتملة في هذا الشهر.</Empty>
        ) : (
          <table>
            <thead>
              <tr>
                <th>الكابتن</th>
                <th>الرحلات</th>
                <th>إجمالي التحصيل</th>
                <th>العمولة</th>
                <th>الصافي</th>
              </tr>
            </thead>
            <tbody>
              {byCaptain.map(([captainId, entry]) => (
                <tr key={captainId}>
                  <td>
                    {captains[captainId]?.name ?? '—'}
                    <div style={{ fontSize: 'var(--fs-2xs)', color: 'var(--muted)', direction: 'ltr' }}>
                      {captains[captainId]?.phone ?? captainId.slice(0, 8)}
                    </div>
                  </td>
                  <td>{entry.trips}</td>
                  <td>{money(entry.gross)}</td>
                  <td>{money(entry.commission)}</td>
                  <td>{money(entry.gross - entry.commission)}</td>
                </tr>
              ))}
            </tbody>
          </table>
        )}
      </div>

      <div className="card" style={{ marginTop: 14 }}>
        <h3>تفاصيل الرحلات</h3>
        {loading ? (
          <Empty>جارٍ التحميل…</Empty>
        ) : trips.length === 0 ? (
          <Empty>لا توجد بيانات.</Empty>
        ) : (
          <table>
            <thead>
              <tr>
                <th>الرحلة</th>
                <th>الكابتن</th>
                <th>السعر</th>
                <th>النسبة</th>
                <th>العمولة</th>
                <th>الاكتمال</th>
              </tr>
            </thead>
            <tbody>
              {trips.map((trip) => (
                <tr key={trip.id}>
                  <td style={{ direction: 'ltr', fontFamily: 'monospace', fontSize: 'var(--fs-2xs)' }}>
                    {trip.id.slice(0, 8)}
                  </td>
                  <td>{captains[trip.captain_id]?.name ?? trip.captain_id.slice(0, 8)}</td>
                  <td>{money(Number(trip.final_price ?? 0))}</td>
                  <td>{Number(trip.commission_rate)}%</td>
                  <td>{money(Number(trip.commission_amount ?? 0))}</td>
                  <td style={{ fontSize: 'var(--fs-xs)' }}>{trip.completed_at ? date(trip.completed_at) : 'لم تكتمل'}</td>
                </tr>
              ))}
            </tbody>
          </table>
        )}
      </div>
    </>
  );
}
