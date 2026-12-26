'use client';

import { useCallback, useEffect, useMemo, useState } from 'react';
import { getSupabase } from '@/lib/supabase';
import { Empty, ErrorNote, Loading, Notice, PageHead, date } from '@/components/ui';

/**
 * What the map promised against what the ride did (migration 20270311).
 *
 * Two figures per trip, side by side: the kilometres and minutes the map gave
 * when the order was placed (`requests.distance_km` / `duration_min`), and the
 * kilometres and minutes that actually happened — summed from the trip's own
 * points between accept and finish, and stored on the trip at the moment it
 * finished. Nothing here is computed in the browser from timestamps.
 *
 * Trips that finished before the app started writing points have no actual, and
 * say so. That is the honest answer: there was no trail, and a row that only
 * kept the last position cannot produce one.
 */

type Trip = {
  id: string;
  request_id: string;
  accepted_at: string | null;
  completed_at: string | null;
  distance_km: number | null;
  duration_min: number | null;
  actual_distance_km: number | null;
  actual_duration_min: number | null;
  status: string | null;
  captain_id: string;
};

type Request = {
  id: string;
  pickup_address: string | null;
  drop_address: string | null;
  distance_km: number | null;
  duration_min: number | null;
};

const num = (value: number | null | undefined): number | null =>
  typeof value === 'number' && Number.isFinite(value) ? value : null;

export default function TripActualsPage() {
  const [trips, setTrips] = useState<Trip[]>([]);
  const [requests, setRequests] = useState<Record<string, Request>>({});
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [bigOnly, setBigOnly] = useState(false);

  const load = useCallback(async () => {
    const sb = getSupabase();
    if (!sb) {
      setError('لم يتم ضبط اتصال Supabase.');
      setLoading(false);
      return;
    }
    setLoading(true);
    const { data, error: loadError } = await sb
      .from('trips')
      .select(
        'id, request_id, accepted_at, completed_at, distance_km, duration_min, actual_distance_km, actual_duration_min, status, captain_id',
      )
      .not('completed_at', 'is', null)
      .order('completed_at', { ascending: false })
      .limit(200);
    if (loadError) {
      setError(loadError.message);
      setLoading(false);
      return;
    }
    const list = (data ?? []) as Trip[];
    setTrips(list);
    setError(null);
    setLoading(false);

    const ids = Array.from(new Set(list.map((trip) => trip.request_id)));
    if (ids.length) {
      const { data: rows } = await sb
        .from('requests')
        .select('id, pickup_address, drop_address, distance_km, duration_min')
        .in('id', ids);
      const map: Record<string, Request> = {};
      ((rows ?? []) as Request[]).forEach((row) => {
        map[row.id] = row;
      });
      setRequests(map);
    }
  }, []);

  useEffect(() => {
    void load();
  }, [load]);

  const rows = useMemo(() => {
    const enriched = trips.map((trip) => {
      const request = requests[trip.request_id];
      const estimateKm = num(request?.distance_km) ?? num(trip.distance_km);
      const estimateMin = num(request?.duration_min) ?? num(trip.duration_min);
      const actualKm = num(trip.actual_distance_km);
      const actualMin = num(trip.actual_duration_min);
      const gapKm = estimateKm !== null && actualKm !== null ? actualKm - estimateKm : null;
      const gapPct =
        gapKm !== null && estimateKm !== null && estimateKm > 0
          ? (gapKm / estimateKm) * 100
          : null;
      const big = gapKm !== null && (Math.abs(gapKm) >= 3 || (gapPct !== null && Math.abs(gapPct) >= 30));
      return { trip, request, estimateKm, estimateMin, actualKm, actualMin, gapKm, gapPct, big };
    });
    const filtered = bigOnly ? enriched.filter((row) => row.big) : enriched;
    // Biggest gap first; trips with no trail last, because a missing number is
    // not a zero.
    return filtered.sort((a, b) => {
      if (a.gapKm === null && b.gapKm === null) return 0;
      if (a.gapKm === null) return 1;
      if (b.gapKm === null) return -1;
      return Math.abs(b.gapKm) - Math.abs(a.gapKm);
    });
  }, [trips, requests, bigOnly]);

  const withActual = trips.filter((trip) => trip.actual_distance_km !== null).length;

  return (
    <div>
      <PageHead
        title="المسافة الفعلية"
        subtitle="اللي الخريطة قالته وقت الطلب جنب اللي الرحلة عملته فعلاً — من نقاط الرحلة نفسها، محسوبة مرة واحدة وقت الإنهاء."
      />

      {error ? <ErrorNote message={error} onRetry={() => void load()} /> : null}

      {!loading ? (
        <Notice tone={withActual === 0 ? 'warn' : 'ok'}>
          {withActual} من {trips.length} رحلة مكتملة عندها مسار متسجّل. الرحلات اللي قبل ما التطبيق يبدأ يسجّل النقاط
          بتظهر فاضية، وده مقصود — مفيش مسار نتحاسب عليه.
        </Notice>
      ) : null}

      <label style={{ display: 'inline-flex', alignItems: 'center', gap: 8, margin: '12px 0' }}>
        <input type="checkbox" checked={bigOnly} onChange={(event) => setBigOnly(event.target.checked)} />
        <span>الفرق الكبير بس (٣ كم أو ٣٠٪ وأكثر)</span>
      </label>

      {loading ? <Loading rows={5} cols={6} /> : null}

      {!loading && rows.length === 0 ? (
        <Empty title="مفيش رحلات هنا">مفيش رحلة مكتملة تطابق الفلتر.</Empty>
      ) : null}

      {rows.length > 0 ? (
        <div style={{ overflowX: 'auto' }}>
          <table className="text-sm" style={{ width: '100%', borderCollapse: 'collapse' }}>
            <thead>
              <tr style={{ textAlign: 'start', borderBottom: '2px solid #e5e7eb' }}>
                <th style={{ padding: 8, textAlign: 'start' }}>المسار</th>
                <th style={{ padding: 8 }}>المقدّر وقت الطلب</th>
                <th style={{ padding: 8 }}>الفعلي</th>
                <th style={{ padding: 8 }}>الفرق</th>
                <th style={{ padding: 8 }}>الإنهاء</th>
              </tr>
            </thead>
            <tbody>
              {rows.map(({ trip, request, estimateKm, estimateMin, actualKm, actualMin, gapKm, gapPct, big }) => (
                <tr
                  key={trip.id}
                  style={{
                    borderBottom: '1px solid #f3f4f6',
                    background: big ? '#fef2f2' : undefined,
                  }}
                >
                  <td style={{ padding: 8 }}>
                    <div>{request?.pickup_address ?? '—'}</div>
                    <div style={{ color: '#6b7280' }}>→ {request?.drop_address ?? '—'}</div>
                    <div className="text-2xs" style={{ color: '#9ca3af' }}>{trip.id}</div>
                  </td>
                  <td style={{ padding: 8, textAlign: 'center' }}>
                    {estimateKm ?? '—'} كم · {estimateMin ?? '—'} د
                  </td>
                  <td style={{ padding: 8, textAlign: 'center' }}>
                    {actualKm === null ? (
                      <span style={{ color: '#9ca3af' }}>مفيش مسار</span>
                    ) : (
                      <>
                        {actualKm} كم · {actualMin ?? '—'} د
                      </>
                    )}
                  </td>
                  <td style={{ padding: 8, textAlign: 'center', color: big ? '#b91c1c' : '#111827' }}>
                    {gapKm === null ? '—' : `${gapKm > 0 ? '+' : ''}${gapKm.toFixed(1)} كم`}
                    {gapPct === null ? '' : ` (${gapPct > 0 ? '+' : ''}${gapPct.toFixed(0)}٪)`}
                  </td>
                  <td style={{ padding: 8, textAlign: 'center', color: '#6b7280' }}>
                    {trip.completed_at ? date(trip.completed_at) : '—'}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      ) : null}
    </div>
  );
}
