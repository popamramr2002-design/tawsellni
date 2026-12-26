'use client';

import { useMemo, useState } from 'react';
import {
  EmptyState,
  ErrorState,
  Field,
  Metric,
  PageHeader,
  Panel,
  Skeleton,
  btnCls,
  cx,
  ghostCls,
  inputCls,
  tableCls,
  tdCls,
  thCls,
} from '@/components/kit';
import { Donut, Heatmap, LineChart, WEEK_DAYS, type Point, type Slice } from '@/components/charts';
import { useToast } from '@/components/toast';
import { dateOnly, downloadCsv, isoDay, money, number } from '@/lib/format';
import { requireClient } from '@/lib/settings';
import { useAsync } from '@/lib/use-async';
import { useServiceNames } from '@/lib/order-kinds';

type Day = {
  day: string;
  trips: number;
  distance_km: number;
  gross: number;
  commission: number;
  new_riders: number;
  new_captains: number;
  topups: number;
  withdrawals: number;
};

type Trip = {
  id: string;
  captain_id: string | null;
  final_price: number | null;
  accepted_at: string;
  completed_at: string | null;
  commission_amount: number | null;
  distance_km: number | null;
};

type ServiceTotals = { rides: number; shipping: number; grocery: number; school: number };

const loadReports = async (fromIso: string, toIso: string) => {
  const sb = requireClient();
  const [report, trips, shipments, grocery, invoices] = await Promise.all([
    sb.rpc('platform_report', { p_from: fromIso, p_to: toIso }),
    sb
      .from('trips')
      .select('id, captain_id, final_price, accepted_at, completed_at, commission_amount, distance_km')
      .gte('accepted_at', fromIso)
      .lte('accepted_at', toIso)
      .limit(5000),
    sb.from('shipments').select('price').gte('created_at', fromIso).lte('created_at', toIso).limit(5000),
    sb.from('grocery_orders').select('total').gte('created_at', fromIso).lte('created_at', toIso).limit(5000),
    sb.from('school_invoices').select('total').gte('created_at', fromIso).lte('created_at', toIso).limit(5000),
  ]);
  if (report.error) throw new Error(`تعذّر تحميل تقرير المنصة: ${report.error.message}`);

  const sums = (rows: unknown[] | null, key: string): number =>
    (rows ?? []).reduce<number>((total, row) => total + Number((row as Record<string, unknown>)[key] ?? 0), 0);

  const serviceTotals: ServiceTotals = {
    rides: sums((trips.data ?? []) as unknown[], 'final_price'),
    shipping: sums((shipments.data ?? []) as unknown[], 'price'),
    grocery: sums((grocery.data ?? []) as unknown[], 'total'),
    school: sums((invoices.data ?? []) as unknown[], 'total'),
  };

  const tripRows = (trips.data ?? []) as Trip[];
  const captainTotals = new Map<string, { trips: number; gross: number }>();
  for (const trip of tripRows) {
    if (!trip.captain_id) continue;
    const current = captainTotals.get(trip.captain_id) ?? { trips: 0, gross: 0 };
    captainTotals.set(trip.captain_id, {
      trips: current.trips + 1,
      gross: current.gross + Number(trip.final_price ?? 0),
    });
  }
  const topIds = [...captainTotals.entries()]
    .sort((a, b) => b[1].trips - a[1].trips)
    .slice(0, 10)
    .map(([id]) => id);
  const names = new Map<string, string>();
  const nameIds = [...captainTotals.keys()];
  if (nameIds.length > 0) {
    const { data } = await sb.from('users').select('id, name, phone').in('id', nameIds);
    for (const user of (data ?? []) as { id: string; name: string | null; phone: string | null }[]) {
      names.set(user.id, user.name ?? user.phone ?? '—');
    }
  }
  const topCaptains = topIds.map((id) => ({
    id,
    name: names.get(id) ?? '—',
    trips: captainTotals.get(id)?.trips ?? 0,
    gross: captainTotals.get(id)?.gross ?? 0,
  }));

  // Per-captain share of the money: the monthly numbers that used to live on
  // `/finance`, over the same `trips` rows the rest of this page reads.
  const share = new Map<string, { trips: number; gross: number; commission: number }>();
  for (const trip of tripRows) {
    if (!trip.captain_id || trip.completed_at === null) continue;
    const entry = share.get(trip.captain_id) ?? { trips: 0, gross: 0, commission: 0 };
    entry.trips += 1;
    entry.gross += Number(trip.final_price ?? 0);
    entry.commission += Number(trip.commission_amount ?? 0);
    share.set(trip.captain_id, entry);
  }
  const captainShare = [...share.entries()]
    .map(([id, entry]) => ({
      id,
      name: names.get(id) ?? '—',
      trips: entry.trips,
      gross: entry.gross,
      commission: entry.commission,
      net: entry.gross - entry.commission,
    }))
    .sort((a, b) => b.gross - a.gross);

  // 7 rows (Saturday first) × 24 hours, from trips.accepted_at.
  const heat: number[][] = Array.from({ length: 7 }, () => Array.from({ length: 24 }, () => 0));
  for (const trip of tripRows) {
    const at = new Date(trip.accepted_at);
    const jsDay = at.getDay(); // 0 = Sunday
    const saturdayFirst = (jsDay + 1) % 7; // Saturday = 0
    heat[saturdayFirst][at.getHours()] += 1;
  }

  return {
    days: (report.data ?? []) as Day[],
    serviceTotals,
    topCaptains,
    captainShare,
    heat,
    trips: tripRows.length,
  };
};

const presets = {
  month: () => {
    const now = new Date();
    const from = new Date(now.getFullYear(), now.getMonth(), 1);
    return { from: isoDay(from), to: isoDay(now) };
  },
  thirty: () => ({ from: isoDay(new Date(Date.now() - 30 * 86400000)), to: isoDay(new Date()) }),
  week: () => ({ from: isoDay(new Date(Date.now() - 7 * 86400000)), to: isoDay(new Date()) }),
};

export default function ReportsPage() {
  const toast = useToast();
  const [from, setFrom] = useState(presets.thirty().from);
  const [to, setTo] = useState(presets.thirty().to);
  const [grain, setGrain] = useState<'day' | 'week'>('day');

  const fromIso = useMemo(() => new Date(`${from}T00:00:00`).toISOString(), [from]);
  const toIso = useMemo(() => new Date(`${to}T23:59:59`).toISOString(), [to]);

  const { data, loading, error, reload } = useAsync(() => loadReports(fromIso, toIso), [fromIso, toIso]);
  const serviceNames = useServiceNames();

  const days = useMemo(() => data?.days ?? [], [data]);

  const totals = useMemo(() => {
    const sum = (key: keyof Day) => days.reduce((acc, row) => acc + Number(row[key] ?? 0), 0);
    const km = sum('distance_km');
    const gross = sum('gross');
    return {
      trips: sum('trips'),
      km,
      gross,
      commission: sum('commission'),
      net: sum('gross') - sum('commission'),
      avgPerKm: km > 0 ? gross / km : 0,
      riders: sum('new_riders'),
      captains: sum('new_captains'),
      topups: sum('topups'),
      withdrawals: sum('withdrawals'),
    };
  }, [days]);

  const revenueSeries: Point[] = useMemo(() => {
    if (grain === 'day') {
      return days.map((row) => ({ label: row.day.slice(8, 10), value: Number(row.gross) }));
    }
    const weeks = new Map<string, number>();
    for (const row of days) {
      const date = new Date(row.day);
      const monday = new Date(date);
      const shift = (date.getDay() + 6) % 7;
      monday.setDate(date.getDate() - shift);
      const key = isoDay(monday);
      weeks.set(key, (weeks.get(key) ?? 0) + Number(row.gross));
    }
    return [...weeks.entries()].map(([key, value]) => ({ label: key.slice(5), value }));
  }, [days, grain]);

  const serviceSlices: Slice[] = useMemo(() => {
    const totals = data?.serviceTotals ?? { rides: 0, shipping: 0, grocery: 0, school: 0 };
    return [
      { label: 'مشاوير', value: Math.round(totals.rides), color: 'var(--brand)' },
      { label: 'شحن', value: Math.round(totals.shipping), color: '#2D9CDB' },
      { label: serviceNames.grocery ?? 'بقالة', value: Math.round(totals.grocery), color: 'var(--accent)' },
      { label: 'مدارس', value: Math.round(totals.school), color: 'var(--warning)' },
    ];
  }, [data]);

  const allServices = serviceSlices.reduce((sum, slice) => sum + slice.value, 0);

  const exportDaily = () => {
    if (days.length === 0) {
      toast.error('لا بيانات للتصدير.');
      return;
    }
    downloadCsv(`platform-report-${from}_${to}`, days as unknown as Record<string, unknown>[]);
  };

  const exportCaptains = () => {
    const rows = data?.topCaptains ?? [];
    if (rows.length === 0) {
      toast.error('لا بيانات كباتن في الفترة.');
      return;
    }
    downloadCsv(`top-captains-${from}_${to}`, rows as unknown as Record<string, unknown>[]);
  };

  const exportServices = () => {
    downloadCsv(
      `service-breakdown-${from}_${to}`,
      serviceSlices.map((slice) => ({ service: slice.label, revenue: slice.value })),
    );
  };

  const exportHeat = () => {
    const matrix = data?.heat ?? [];
    const rows = matrix.flatMap((row, dayIndex) =>
      row.map((value, hour) => ({ day: WEEK_DAYS[dayIndex], hour, trips: value })),
    );
    downloadCsv(`peak-hours-${from}_${to}`, rows);
  };

  return (
    <>
      <PageHeader
        title="التقارير"
        subtitle="الإيرادات والخدمات وأفضل الكباتن وساعات الذروة لكل الخدمات، مع تصدير CSV. اختَر الفترة اللي عايزها، وشهر واحد يبقى من «هذا الشهر»."
        actions={
          <button type="button" className={ghostCls} onClick={reload}>
            تحديث
          </button>
        }
      />

      {error ? <div className="mb-4"><ErrorState message={error} onRetry={reload} /></div> : null}

      <Panel title="الفترة" className="mb-4">
        <div className="flex flex-wrap items-end gap-2">
          <Field label="من" className="w-40">
            <input className={inputCls} type="date" dir="ltr" value={from} onChange={(event) => setFrom(event.target.value)} />
          </Field>
          <Field label="إلى" className="w-40">
            <input className={inputCls} type="date" dir="ltr" value={to} onChange={(event) => setTo(event.target.value)} />
          </Field>
          <button
            type="button"
            className={ghostCls}
            onClick={() => {
              const next = presets.month();
              setFrom(next.from);
              setTo(next.to);
            }}
          >
            هذا الشهر
          </button>
          <button
            type="button"
            className={ghostCls}
            onClick={() => {
              const next = presets.thirty();
              setFrom(next.from);
              setTo(next.to);
            }}
          >
            ٣٠ يومًا
          </button>
          <button
            type="button"
            className={ghostCls}
            onClick={() => {
              const next = presets.week();
              setFrom(next.from);
              setTo(next.to);
            }}
          >
            ٧ أيام
          </button>
          <span className={cx('text-2xs text-muted')}>
            من {dateOnly(fromIso)} إلى {dateOnly(toIso)}
          </span>
        </div>
      </Panel>

      <div className="mb-4 grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
        <Metric label="رحلات مكتملة" value={loading ? '…' : number(totals.trips)} hint={`${data?.trips ?? 0} رحلة في trips`} />
        <Metric label="إجمالي قيمة الرحلات" value={money(totals.gross)} />
        <Metric label="عمولات المنصة" value={money(totals.commission)} />
        <Metric label="صافي أرباح الكباتن" value={money(totals.net)} />
        <Metric label="متوسط سعر الكيلومتر" value={money(totals.avgPerKm)} hint={`${number(totals.km, 1)} كم`} />
        <Metric label="إجمالي كل الخدمات" value={money(allServices)} hint="رحلات + شحن + محلك + مدارس" />
        <Metric label="إيداعات معتمدة" value={money(totals.topups)} />
        <Metric label="سحوبات معتمدة" value={money(totals.withdrawals)} />
        <Metric label="حسابات جديدة" value={`${number(totals.riders)} راكب · ${number(totals.captains)} كابتن`} />
      </div>

      <div className="flex flex-col gap-4">
        <Panel
          title="الإيراد عبر الزمن"
          description="قيمة الرحلات من الدالة platform_report."
          actions={
            <div className="flex items-center gap-1.5">
              <button
                type="button"
                className={grain === 'day' ? btnCls : ghostCls}
                onClick={() => setGrain('day')}
              >
                يومي
              </button>
              <button
                type="button"
                className={grain === 'week' ? btnCls : ghostCls}
                onClick={() => setGrain('week')}
              >
                أسبوعي
              </button>
              <button type="button" className={ghostCls} onClick={exportDaily}>
                CSV
              </button>
            </div>
          }
        >
          {loading ? <Skeleton className="h-48" /> : <LineChart points={revenueSeries} ariaLabel="منحنى الإيراد" />}
        </Panel>

        <div className="grid gap-4 lg:grid-cols-2">
          <Panel
            title="توزيع الإيراد حسب الخدمة"
            description="مجموع القيم في الفترة لكل خدمة."
            actions={
              <button type="button" className={ghostCls} onClick={exportServices}>
                CSV
              </button>
            }
          >
            {loading ? (
              <Skeleton className="h-40" />
            ) : allServices === 0 ? (
              <EmptyState icon="🍩" title="لا إيراد في الفترة" message="جرّب توسيع المدى الزمني." />
            ) : (
              <Donut slices={serviceSlices} ariaLabel="توزيع الإيراد حسب الخدمة" />
            )}
          </Panel>

          <Panel
            title="أفضل 10 كباتن"
            description="حسب عدد الرحلات في الفترة."
            actions={
              <button type="button" className={ghostCls} onClick={exportCaptains}>
                CSV
              </button>
            }
          >
            {loading ? (
              <Skeleton className="h-40" />
            ) : (data?.topCaptains.length ?? 0) === 0 ? (
              <EmptyState icon="🏅" title="لا رحلات في الفترة" message="لا يمكن ترتيب الكباتن بلا رحلات." />
            ) : (
              <table className={tableCls}>
                <thead>
                  <tr className="border-b border-line">
                    <th className={thCls}>#</th>
                    <th className={thCls}>الكابتن</th>
                    <th className={thCls}>رحلات</th>
                    <th className={thCls}>إجمالي</th>
                  </tr>
                </thead>
                <tbody>
                  {(data?.topCaptains ?? []).map((captain, index) => (
                    <tr key={captain.id} className="border-b border-line/50">
                      <td className={tdCls}>{index + 1}</td>
                      <td className={tdCls}>{captain.name}</td>
                      <td className={tdCls}>{captain.trips}</td>
                      <td className={cx(tdCls, 'whitespace-nowrap')}>{money(captain.gross)}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            )}
          </Panel>
        </div>

        <Panel
          title="العمولات وأرباح الكباتن"
          description="نفس أرقام ملخص الشهر، على الفترة المختارة: الرحلات المكتملة بس، وعمولة كل رحلة زي ما اتسجّلت وقت الإتمام."
        >
          {loading ? (
            <Skeleton className="h-40" />
          ) : (data?.captainShare.length ?? 0) === 0 ? (
            <EmptyState icon="💰" title="لا رحلات مكتملة في الفترة" message="العمولة تُحسب لحظة إتمام الرحلة، فلا شيء يُعرض قبل أول رحلة مكتملة." />
          ) : (
            <div className="overflow-x-auto">
              <table className={tableCls}>
                <thead>
                  <tr className="border-b border-line">
                    <th className={thCls}>الكابتن</th>
                    <th className={thCls}>رحلات مكتملة</th>
                    <th className={thCls}>إجمالي التحصيل</th>
                    <th className={thCls}>عمولة المنصة</th>
                    <th className={thCls}>صافي الكابتن</th>
                  </tr>
                </thead>
                <tbody>
                  {(data?.captainShare ?? []).map((row) => (
                    <tr key={row.id} className="border-b border-line/50">
                      <td className={tdCls}>{row.name}</td>
                      <td className={tdCls}>{number(row.trips)}</td>
                      <td className={cx(tdCls, 'whitespace-nowrap')}>{money(row.gross)}</td>
                      <td className={cx(tdCls, 'whitespace-nowrap')}>{money(row.commission)}</td>
                      <td className={cx(tdCls, 'whitespace-nowrap')}>{money(row.net)}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </Panel>

        <Panel
          title="ساعات الذروة"
          description="عدد الرحلات لكل ساعة في أيام الأسبوع (السبت أول الأسبوع)."
          actions={
            <button type="button" className={ghostCls} onClick={exportHeat}>
              CSV
            </button>
          }
        >
          {loading ? <Skeleton className="h-40" /> : <Heatmap matrix={data?.heat ?? []} ariaLabel="خريطة ساعات الذروة" />}
        </Panel>

        <Panel
          title="التفصيل اليومي"
          actions={
            <button type="button" className={ghostCls} onClick={exportDaily}>
              CSV
            </button>
          }
        >
          {loading ? (
            <Skeleton className="h-40" />
          ) : days.length === 0 ? (
            <EmptyState icon="📈" title="لا بيانات" message="لا رحلات مسجّلة في هذه الفترة." />
          ) : (
            <div className="overflow-x-auto">
              <table className={tableCls}>
                <thead>
                  <tr className="border-b border-line">
                    <th className={thCls}>اليوم</th>
                    <th className={thCls}>رحلات</th>
                    <th className={thCls}>كم</th>
                    <th className={thCls}>متوسط/كم</th>
                    <th className={thCls}>التحصيل</th>
                    <th className={thCls}>العمولة</th>
                    <th className={thCls}>إيداعات</th>
                    <th className={thCls}>سحوبات</th>
                    <th className={thCls}>عملاء جدد</th>
                    <th className={thCls}>كباتن جدد</th>
                  </tr>
                </thead>
                <tbody>
                  {days.map((row) => (
                    <tr key={row.day} className="border-b border-line/50">
                      <td className={tdCls}>{row.day}</td>
                      <td className={tdCls}>{row.trips}</td>
                      <td className={tdCls}>{Number(row.distance_km).toFixed(1)}</td>
                      <td className={tdCls}>
                        {Number(row.distance_km) > 0 ? money(Number(row.gross) / Number(row.distance_km)) : '—'}
                      </td>
                      <td className={tdCls}>{money(row.gross)}</td>
                      <td className={tdCls}>{money(row.commission)}</td>
                      <td className={tdCls}>{money(row.topups)}</td>
                      <td className={tdCls}>{money(row.withdrawals)}</td>
                      <td className={tdCls}>{row.new_riders}</td>
                      <td className={tdCls}>{row.new_captains}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </Panel>
      </div>
    </>
  );
}
