'use client';

import Link from 'next/link';
import { useState } from 'react';
import { getSupabase } from '@/lib/supabase';
import { Badge, EmptyState, ErrorState, PageHeader, Panel, Skeleton, SkeletonTable, cx } from '@/components/kit';
import { Icon, type IconName } from '@/components/icons';
import { useAsync } from '@/lib/use-async';
import { date, money } from '@/components/ui';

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

type ServiceRow = { code: string; name_ar: string; active: boolean; sort_order: number };

type Dashboard = {
  overview: Overview;
  trips: Trip[];
  services: ServiceRow[];
  newRiders: number;
  /** Requests waiting for the owner to send the code himself (20270104). */
  pendingCodes: number;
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

const loadDashboard = async (): Promise<Dashboard> => {
  const sb = getSupabase();
  if (!sb) throw new Error('لم يتم ضبط اتصال Supabase في .env.local.');
  const weekAgo = new Date(Date.now() - 7 * 24 * 60 * 60 * 1000).toISOString();
  const [overview, trips, services, newRiders, pendingCodes] = await Promise.all([
    sb.rpc('admin_overview'),
    sb
      .from('trips')
      .select('id, final_price, commission_amount, accepted_at, completed_at')
      .order('accepted_at', { ascending: false })
      .limit(6),
    sb.from('services').select('code, name_ar, active, sort_order').order('sort_order', { ascending: true }),
    sb
      .from('users')
      .select('id', { count: 'exact', head: true })
      .eq('role', 'rider')
      .gte('created_at', weekAgo),
    // A project without 20270104 answers with an error; the dashboard shows 0
    // instead of failing the whole page.
    sb.rpc('admin_manual_otp_pending'),
  ]);
  if (overview.error) {
    throw new Error(
      'تعذّر تحميل لوحة المعلومات. تأكد من تطبيق 0020_admin_dashboard.sql وصلاحيات الأدمن.',
    );
  }
  return {
    overview: { ...EMPTY, ...((overview.data ?? {}) as Partial<Overview>) },
    trips: (trips.data ?? []) as Trip[],
    services: (services.data ?? []) as ServiceRow[],
    newRiders: newRiders.count ?? 0,
    pendingCodes: Array.isArray(pendingCodes.data) ? pendingCodes.data.length : 0,
  };
};

type Kpi = {
  label: string;
  value: string | number;
  hint?: string;
  icon: IconName;
  tone?: 'alert' | 'ok';
  href?: string;
};

/** One block of numbers, and the page that owns them. */
type Board = {
  id: string;
  title: string;
  /** Where the detail lives. The numbers are a summary of that page, never a
   *  second copy of it. */
  href: string;
  kpis: (data: Dashboard) => Kpi[];
};

const sumBalance = (o: Overview) => Number(o.pending_topups_amount ?? 0);

const BOARDS: Board[] = [
  {
    id: 'movement',
    title: 'الطلبات والحركة',
    href: '/orders',
    kpis: ({ overview: o }) => [
      {
        label: 'طلبات مفتوحة',
        value: o.open_requests,
        hint: 'لم يقبلها كابتن بعد',
        icon: 'receipt',
        tone: o.open_requests > 0 ? 'alert' : undefined,
      },
      { label: 'رحلات جارية', value: o.active_trips, hint: 'بدأت ولم تُكمل', icon: 'scooter' },
      {
        label: 'رحلات مكتملة',
        value: o.trips_completed,
        hint: 'تم تحصيل أجرتها',
        icon: 'grid',
        tone: 'ok',
      },
      {
        label: 'شكاوى مفتوحة',
        value: o.open_complaints,
        hint: 'تذاكر لسه ما اتحلّتش',
        icon: 'message',
        tone: o.open_complaints > 0 ? 'alert' : undefined,
        href: '/complaints',
      },
    ],
  },
  {
    id: 'people',
    title: 'الناس',
    href: '/users',
    kpis: ({ overview: o, newRiders }) => [
      { label: 'عملاء مسجلون', value: o.riders, icon: 'users' },
      { label: 'عملاء جدد هذا الأسبوع', value: newRiders, icon: 'chart', tone: newRiders > 0 ? 'ok' : undefined },
      { label: 'كباتن مسجلون', value: o.captains, icon: 'scooter' },
      {
        label: 'وثائق بانتظار المراجعة',
        value: o.pending_docs,
        hint: 'توقف قبول الكابتن',
        icon: 'shield',
        tone: o.pending_docs > 0 ? 'alert' : undefined,
      },
    ],
  },
  {
    id: 'money',
    title: 'الفلوس',
    href: '/reports',
    kpis: ({ overview: o }) => [
      { label: 'إجمالي التحصيل', value: money(o.gross), icon: 'wallet' },
      { label: 'عمولات المنصة', value: money(o.commission), icon: 'chart', tone: 'ok' },
      { label: 'أرصدة المحافظ المستحقة', value: money(o.wallet_liability), icon: 'wallet' },
      { label: 'متوسط سعر الكيلومتر', value: money(o.avg_per_km), icon: 'map' },
      { label: 'إيداعات اليوم', value: money(o.topups_today), icon: 'receipt' },
      { label: 'سحوبات اليوم', value: money(o.withdrawals_today), icon: 'receipt' },
      {
        label: 'إيداعات معلّقة',
        value: o.pending_topups,
        hint: money(sumBalance(o)),
        icon: 'bell',
        tone: o.pending_topups > 0 ? 'alert' : undefined,
        href: '/payments',
      },
      {
        label: 'سحوبات معلّقة',
        value: o.pending_withdrawals,
        icon: 'bell',
        tone: o.pending_withdrawals > 0 ? 'alert' : undefined,
        href: '/payments',
      },
    ],
  },
  {
    id: 'services',
    title: 'الخدمات والمحتوى',
    href: '/services',
    kpis: ({ overview: o, services }) => {
      const active = services.filter((service) => service.active).length;
      return [
        { label: 'خدمات مفعّلة', value: active, icon: 'tag', tone: active > 0 ? 'ok' : 'alert' },
        { label: 'خدمات معطّلة', value: services.length - active, icon: 'flag' },
        { label: 'منشورات الأخبار', value: o.published_posts, icon: 'message' },
        { label: 'تعليقات اليوم', value: o.new_comments_today, icon: 'message' },
      ];
    },
  },
];

/** What every number above means, in one place instead of one tab each. */
const MEANING: Array<[string, string]> = [
  ['طلبات مفتوحة', 'طلبات لم يقبلها كابتن بعد'],
  ['رحلات جارية', 'رحلات بدأت ولم تُكمل'],
  ['رحلات مكتملة', 'رحلات انتهت وتم تحصيل أجرتها'],
  ['شكاوى مفتوحة', 'تذاكر دعم لم تُغلق'],
  ['وثائق بانتظار المراجعة', 'وثائق كابتن توقف قبوله حتى تُراجع'],
  ['إجمالي التحصيل', 'مجموع الأجرة النهائية لكل رحلة مكتملة'],
  ['عمولات المنصة', 'حصة المنصة بعد خصم نصيب الكابتن'],
  ['أرصدة المحافظ المستحقة', 'ما على المنصة ردّه للعملاء والكباتن'],
  ['إيداعات معلّقة', 'تحويلات بانتظار مراجعتك قبل إضافة الرصيد'],
  ['سحوبات معلّقة', 'طلبات تحويل بانتظارك قبل الخصم'],
];

function KpiCard({ kpi }: { kpi: Kpi }) {
  const body = (
    <>
      <span className="kpi-label">
        <Icon name={kpi.icon} size={14} />
        {kpi.label}
      </span>
      <span className="kpi-value">{kpi.value}</span>
      {kpi.hint ? <span className="kpi-hint">{kpi.hint}</span> : null}
    </>
  );
  if (kpi.href) {
    return (
      <Link href={kpi.href} className={cx('kpi', kpi.tone, 'kpi-link')}>
        {body}
      </Link>
    );
  }
  return <div className={cx('kpi', kpi.tone)}>{body}</div>;
}

function Accordion({ title, children }: { title: string; children: React.ReactNode }) {
  const [open, setOpen] = useState(false);
  return (
    <div className="accordion-item">
      <button
        type="button"
        className="accordion-head"
        aria-expanded={open}
        onClick={() => setOpen((value) => !value)}
      >
        <Icon name="chevron" size={14} className="chev" />
        {title}
      </button>
      {open ? <div className="accordion-body">{children}</div> : null}
    </div>
  );
}

type Decision = { label: string; hint: string; value: number; href: string; icon: IconName; tone?: 'alert' };

export default function OverviewPage() {
  const { data, loading, error, reload } = useAsync<Dashboard>(loadDashboard, []);
  const services = data?.services ?? [];
  const overview = data?.overview;

  // What he actually opens the panel to do, in the order it hurts.
  const decisions: Decision[] = [
    {
      label: 'أكواد دخول مستنية',
      hint: 'سواق مستني كود منك على واتساب',
      value: data?.pendingCodes ?? 0,
      href: '/otp',
      icon: 'message',
      tone: (data?.pendingCodes ?? 0) > 0 ? 'alert' : undefined,
    },
    {
      label: 'إيداعات معلّقة',
      hint: 'تحويلات بانتظار المراجعة',
      value: overview?.pending_topups ?? 0,
      href: '/payments',
      icon: 'wallet',
      tone: (overview?.pending_topups ?? 0) > 0 ? 'alert' : undefined,
    },
    {
      label: 'سحوبات معلّقة',
      hint: 'طلبات تحويل للكباتن',
      value: overview?.pending_withdrawals ?? 0,
      href: '/payments',
      icon: 'receipt',
      tone: (overview?.pending_withdrawals ?? 0) > 0 ? 'alert' : undefined,
    },
    {
      label: 'وثائق كباتن',
      hint: 'مستنية اعتماد أو رفض',
      value: overview?.pending_docs ?? 0,
      href: '/users',
      icon: 'shield',
      tone: (overview?.pending_docs ?? 0) > 0 ? 'alert' : undefined,
    },
    {
      label: 'شكاوى مفتوحة',
      hint: 'تذاكر لسه ما اتحلّتش',
      value: overview?.open_complaints ?? 0,
      href: '/complaints',
      icon: 'message',
      tone: (overview?.open_complaints ?? 0) > 0 ? 'alert' : undefined,
    },
  ];

  return (
    <>
      <PageHeader
        title="لوحة المعلومات"
        subtitle="ملخّص النهارده من كل أقسام البرنامج. كل رقم هنا يفتح الصفحة اللي فيها تفاصيله — الأرقام ملخّص، مش نسخة تانية."
        actions={
          <>
            <Link href="/otp" className="btn">
              <Icon name="message" size={16} /> أكواد الدخول
            </Link>
            <button type="button" className="btn btn-ghost" onClick={reload} disabled={loading}>
              {loading ? 'جارٍ التحديث…' : 'تحديث'}
            </button>
          </>
        }
      />

      {error ? <ErrorState message={error} onRetry={reload} /> : null}

      <section className="action-grid" aria-label="مستني قرارك">
        {decisions.map((item) => (
          <Link key={item.label} href={item.href} className={cx('action-card', item.tone)}>
            <span className="action-icon">
              <Icon name={item.icon} size={18} />
            </span>
            <span className="action-text">
              <strong>{item.label}</strong>
              <small>{item.hint}</small>
            </span>
            <span className="action-value">{loading ? '—' : item.value}</span>
          </Link>
        ))}
      </section>

      {loading || !data ? (
        <div className="kpi-grid">
          {[0, 1, 2, 3, 4, 5, 6, 7].map((key) => (
            <div key={key} className="kpi">
              <Skeleton className="h-3 w-24" />
              <Skeleton className="mt-2 h-6 w-16" />
            </div>
          ))}
        </div>
      ) : (
        BOARDS.map((board) => (
          <section className="board" key={board.id} aria-labelledby={`board-${board.id}`}>
            <div className="board-head">
              <h2 id={`board-${board.id}`}>{board.title}</h2>
              <Link href={board.href} className="btn-link">
                التفاصيل
                <Icon name="chevron" size={13} />
              </Link>
            </div>
            <div className="kpi-grid">
              {board.kpis(data).map((kpi) => (
                <KpiCard key={`${board.id}-${kpi.label}`} kpi={kpi} />
              ))}
            </div>
          </section>
        ))
      )}

      <div className="split-2" style={{ marginTop: 'var(--sp-4)' }}>
        <Panel title="آخر الرحلات" description="أحدث ست رحلات دخلت النظام.">
          {loading ? (
            <SkeletonTable rows={4} cols={3} />
          ) : (data?.trips.length ?? 0) === 0 ? (
            <EmptyState
              icon="🛵"
              title="لا توجد رحلات بعد"
              message="ستظهر أول رحلة هنا بمجرد قبول كابتن لطلب."
            />
          ) : (
            <div className="table-wrap">
              <table className="stack">
                <thead>
                  <tr>
                    <th>الرحلة</th>
                    <th>السعر النهائي</th>
                    <th>العمولة</th>
                    <th>الاكتمال</th>
                  </tr>
                </thead>
                <tbody>
                  {(data?.trips ?? []).map((trip) => (
                    <tr key={trip.id}>
                      <td data-label="الرحلة" className="mono" style={{ direction: 'ltr', fontSize: 'var(--fs-2xs)' }}>
                        {trip.id.slice(0, 8)}
                      </td>
                      <td data-label="السعر">{money(Number(trip.final_price ?? 0))}</td>
                      <td data-label="العمولة">{money(Number(trip.commission_amount ?? 0))}</td>
                      <td data-label="الاكتمال">{date(trip.completed_at)}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </Panel>

        <Panel title="حالة الخدمات" description="ما يراه العميل في الشاشة الرئيسية الآن.">
          {loading ? (
            <SkeletonTable rows={3} cols={2} />
          ) : services.length === 0 ? (
            <EmptyState icon="🗂" title="لا توجد خدمات في الجدول" message="أضف خدمة من صفحة الخدمات لتظهر هنا." />
          ) : (
            <div className="stack">
              {services.map((service) => (
                <div key={service.code} className="service-line">
                  <span>{service.name_ar}</span>
                  {service.active ? <Badge tone="ok">مفعّلة</Badge> : <Badge tone="warn">قريبًا</Badge>}
                </div>
              ))}
              <Link href="/services" className="btn btn-ghost" style={{ justifySelf: 'start' }}>
                إدارة الخدمات
              </Link>
            </div>
          )}
        </Panel>
      </div>

      <div className="accordion" style={{ marginTop: 'var(--sp-4)' }}>
        <Accordion title="ماذا يعني كل رقم؟">
          <table>
            <tbody>
              {MEANING.map(([label, value]) => (
                <tr key={label}>
                  <td style={{ color: 'var(--muted)', whiteSpace: 'nowrap' }}>{label}</td>
                  <td>{value}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </Accordion>
      </div>
    </>
  );
}
