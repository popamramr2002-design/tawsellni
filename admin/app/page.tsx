'use client';

import Link from 'next/link';
import { useEffect, useState } from 'react';
import { getSupabase } from '@/lib/supabase';
import { Empty, Notice, PageHead, Stat, date, money } from '@/components/ui';

type Overview = {
  riders: number;
  captains: number;
  open_requests: number;
  active_trips: number;
  pending_docs: number;
  open_complaints: number;
  pending_topups: number;
  pending_withdrawals: number;
  pending_topups_amount: number;
  wallet_liability: number;
  trips_completed: number;
  gross: number;
  commission: number;
  distance_km: number;
  avg_per_km: number;
  topups_today: number;
  withdrawals_today: number;
  published_posts: number;
  new_comments_today: number;
};

type Trip = {
  id: string;
  final_price: number | null;
  commission_amount: number | null;
  accepted_at: string;
  completed_at: string | null;
};

const EMPTY: Overview = {
  riders: 0,
  captains: 0,
  open_requests: 0,
  active_trips: 0,
  pending_docs: 0,
  open_complaints: 0,
  pending_topups: 0,
  pending_withdrawals: 0,
  pending_topups_amount: 0,
  wallet_liability: 0,
  trips_completed: 0,
  gross: 0,
  commission: 0,
  distance_km: 0,
  avg_per_km: 0,
  topups_today: 0,
  withdrawals_today: 0,
  published_posts: 0,
  new_comments_today: 0,
};

export default function OverviewPage() {
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [stats, setStats] = useState<Overview>(EMPTY);
  const [recent, setRecent] = useState<Trip[]>([]);

  useEffect(() => {
    const load = async () => {
      const sb = getSupabase();
      if (!sb) return;
      try {
        const [{ data: overview, error: overviewError }, { data: latest, error: tripsError }] =
          await Promise.all([
            sb.rpc('admin_overview'),
            sb
              .from('trips')
              .select('id, final_price, commission_amount, accepted_at, completed_at')
              .order('accepted_at', { ascending: false })
              .limit(6),
          ]);
        if (overviewError) throw overviewError;
        if (tripsError) throw tripsError;
        setStats({ ...EMPTY, ...((overview ?? {}) as Partial<Overview>) });
        setRecent((latest ?? []) as Trip[]);
      } catch (err) {
        console.error(err);
        setError(
          'تعذّر تحميل لوحة المعلومات. تأكد من تطبيق الترحيل 0020_admin_dashboard.sql وصلاحيات الأدمن.',
        );
      } finally {
        setLoading(false);
      }
    };
    void load();
  }, []);

  const quickLinks = [
    { href: '/payments', label: 'مراجعة الإيداعات والسحوبات', hint: `${stats.pending_topups + stats.pending_withdrawals} طلب معلّق` },
    { href: '/reports', label: 'تقارير الرحلات والكيلومترات', hint: 'يومي وشهري' },
    { href: '/news', label: 'نشر آخر الأخبار', hint: `${stats.published_posts} منشور` },
    { href: '/documents', label: 'مراجعة وثائق الكباتن', hint: `${stats.pending_docs} وثيقة` },
    { href: '/schools', label: 'توصيل طلاب المدارس', hint: 'مقاعد فان وملاكي شهرية' },
  ];

  return (
    <>
      <PageHead
        title="لوحة المعلومات"
        subtitle="صورة شاملة للتشغيل: المستخدمون، الرحلات، الكيلومترات، العمولات، المحافظ والأخبار."
      />
      {error ? <Notice tone="error">{error}</Notice> : null}

      <div className="grid stats">
        <Stat label="عملاء" value={loading ? '…' : stats.riders} />
        <Stat label="كباتن" value={loading ? '…' : stats.captains} />
        <Stat label="طلبات مفتوحة" value={loading ? '…' : stats.open_requests} />
        <Stat label="رحلات جارية" value={loading ? '…' : stats.active_trips} />
        <Stat label="رحلات مكتملة" value={loading ? '…' : stats.trips_completed} />
        <Stat label="إجمالي الكيلومترات" value={`${Number(stats.distance_km).toFixed(1)} كم`} />
        <Stat label="متوسط سعر الكيلومتر" value={money(stats.avg_per_km)} />
        <Stat label="إجمالي الرحلات" value={money(stats.gross)} />
        <Stat label="عمولات المنصة" value={money(stats.commission)} />
        <Stat label="أرصدة المحافظ" value={money(stats.wallet_liability)} />
        <Stat label="إيداعات اليوم" value={money(stats.topups_today)} />
        <Stat label="سحوبات اليوم" value={money(stats.withdrawals_today)} />
        <Stat label="إيداعات معلّقة" value={loading ? '…' : stats.pending_topups} hint={money(stats.pending_topups_amount)} />
        <Stat label="سحوبات معلّقة" value={loading ? '…' : stats.pending_withdrawals} />
        <Stat label="وثائق بانتظار المراجعة" value={loading ? '…' : stats.pending_docs} />
        <Stat label="شكاوى مفتوحة" value={loading ? '…' : stats.open_complaints} />
        <Stat label="منشورات الأخبار" value={loading ? '…' : stats.published_posts} />
        <Stat label="تعليقات اليوم" value={loading ? '…' : stats.new_comments_today} />
      </div>

      <div className="card" style={{ marginTop: 16 }}>
        <h3>اختصارات سريعة</h3>
        <div style={{ display: 'grid', gap: 8 }}>
          {quickLinks.map((link) => (
            <Link
              key={link.href}
              href={link.href}
              style={{ display: 'flex', justifyContent: 'space-between', padding: '10px 0', borderBottom: '1px solid var(--border)' }}
            >
              <span>{link.label}</span>
              <span style={{ fontSize: 12, color: 'var(--muted)' }}>{link.hint}</span>
            </Link>
          ))}
        </div>
      </div>

      <div className="card" style={{ marginTop: 16 }}>
        <h3>آخر الرحلات</h3>
        {recent.length === 0 ? (
          <Empty>لا توجد رحلات بعد.</Empty>
        ) : (
          <table>
            <thead>
              <tr>
                <th>الرحلة</th>
                <th>السعر النهائي</th>
                <th>العمولة</th>
                <th>البدء</th>
                <th>الاكتمال</th>
              </tr>
            </thead>
            <tbody>
              {recent.map((trip) => (
                <tr key={trip.id}>
                  <td style={{ direction: 'ltr', fontFamily: 'monospace', fontSize: 11 }}>
                    {trip.id.slice(0, 8)}
                  </td>
                  <td>{money(Number(trip.final_price ?? 0))}</td>
                  <td>{money(Number(trip.commission_amount ?? 0))}</td>
                  <td>{date(trip.accepted_at)}</td>
                  <td>{date(trip.completed_at)}</td>
                </tr>
              ))}
            </tbody>
          </table>
        )}
      </div>
    </>
  );
}
