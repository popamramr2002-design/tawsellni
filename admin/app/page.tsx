'use client';

import Link from 'next/link';
import { useMemo, useState } from 'react';
import { getSupabase } from '@/lib/supabase';
import { Badge, EmptyState, ErrorState, Panel, Skeleton, Tabs, cx } from '@/components/kit';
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
  const [overview, trips, services, newRiders] = await Promise.all([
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
  };
};

type Kpi = { label: string; value: string | number; hint?: string; icon: IconName; tone?: 'alert' | 'ok' };

type TabDef = {
  id: string;
  label: string;
  icon: IconName;
  description: string;
  kpis: (data: Dashboard) => Kpi[];
  details: { title: string; rows: Array<[string, string | number]> }[];
  link: { href: string; label: string };
};

const sumBalance = (o: Overview) => Number(o.pending_topups_amount ?? 0);

const TABS: TabDef[] = [
  {
    id: 'operations',
    label: 'العمليات',
    icon: 'receipt',
    description: 'حركة الطلبات الآن: المفتوح، الجاري، المكتمل، والملغى.',
    kpis: ({ overview: o }) => [
      { label: 'طلبات مفتوحة', value: o.open_requests, icon: 'receipt', tone: o.open_requests > 0 ? 'alert' : undefined },
      { label: 'رحلات جارية', value: o.active_trips, icon: 'scooter' },
      { label: 'رحلات مكتملة', value: o.trips_completed, icon: 'grid', tone: 'ok' },
      { label: 'شكاوى مفتوحة', value: o.open_complaints, icon: 'message', tone: o.open_complaints > 0 ? 'alert' : undefined },
    ],
    details: [
      {
        title: 'ماذا يعني كل رقم؟',
        rows: [
          ['طلبات مفتوحة', 'طلبات لم يقبلها كابتن بعد'],
          ['رحلات جارية', 'رحلات بدأت ولم تُكمل'],
          ['رحلات مكتملة', 'رحلات انتهت وتم تحصيل أجرتها'],
          ['شكاوى مفتوحة', 'تذاكر دعم لم تُغلق'],
        ],
      },
    ],
    link: { href: '/orders', label: 'فتح الطلبات المباشرة' },
  },
  {
    id: 'fleet',
    label: 'الأسطول',
    icon: 'scooter',
    description: 'الكباتن المتاحون والوثائق التي توقف القبول.',
    kpis: ({ overview: o }) => [
      { label: 'كباتن مسجلون', value: o.captains, icon: 'users' },
      { label: 'وثائق بانتظار المراجعة', value: o.pending_docs, icon: 'receipt', tone: o.pending_docs > 0 ? 'alert' : undefined },
      { label: 'رحلات جارية', value: o.active_trips, icon: 'shield', tone: 'ok' },
      { label: 'شكاوى مفتوحة', value: o.open_complaints, icon: 'siren' },
    ],
    details: [
      {
        title: 'قواعد قبول الكباتن',
        rows: [
          ['العمر الأدنى', 'يُضبط من إعدادات الكباتن'],
          ['حد الرصيد الأدنى', 'يمنع قبول الشحنة برصيد غير كافٍ'],
          ['نسبة العمولة', 'تُقرأ من التسعير والمستويات'],
        ],
      },
    ],
    link: { href: '/documents', label: 'مراجعة الوثائق' },
  },
  {
    id: 'finance',
    label: 'المال',
    icon: 'wallet',
    description: 'إجمالي التحصيل والعمولات والتزامات المحافظ.',
    kpis: ({ overview: o }) => [
      { label: 'إجمالي الرحلات', value: money(o.gross), icon: 'wallet' },
      { label: 'عمولات المنصة', value: money(o.commission), icon: 'chart', tone: 'ok' },
      { label: 'أرصدة المحافظ المستحقة', value: money(o.wallet_liability), icon: 'wallet' },
      { label: 'متوسط سعر الكيلومتر', value: money(o.avg_per_km), icon: 'map' },
      { label: 'إيداعات اليوم', value: money(o.topups_today), icon: 'receipt' },
      { label: 'سحوبات اليوم', value: money(o.withdrawals_today), icon: 'receipt' },
      { label: 'إيداعات معلّقة', value: o.pending_topups, hint: money(sumBalance(o)), icon: 'bell', tone: o.pending_topups > 0 ? 'alert' : undefined },
      { label: 'سحوبات معلّقة', value: o.pending_withdrawals, icon: 'bell', tone: o.pending_withdrawals > 0 ? 'alert' : undefined },
    ],
    details: [
      {
        title: 'من أين تأتي الأرقام؟',
        rows: [
          ['إجمالي الرحلات', 'مجموع الأجرة النهائية لكل رحلة مكتملة'],
          ['العمولات', 'حصة المنصة بعد خصم نصيب الكابتن'],
          ['أرصدة المحافظ', 'ما على المنصة ردّه للعملاء والكباتن'],
        ],
      },
    ],
    link: { href: '/payments', label: 'مراجعة المدفوعات' },
  },
  {
    id: 'users',
    label: 'المستخدمون',
    icon: 'users',
    description: 'قاعدة العملاء ونموّها وحدود الاستخدام.',
    kpis: ({ overview: o, newRiders }) => [
      { label: 'عملاء مسجلون', value: o.riders, icon: 'users' },
      { label: 'عملاء جدد هذا الأسبوع', value: newRiders, icon: 'chart', tone: newRiders > 0 ? 'ok' : undefined },
      { label: 'طلبات مفتوحة', value: o.open_requests, icon: 'receipt' },
      { label: 'تعليقات اليوم', value: o.new_comments_today, icon: 'message' },
    ],
    details: [
      {
        title: 'سياسات المستخدمين',
        rows: [
          ['حد الطلبات', 'أقصى عدد طلبات يومية لكل حساب'],
          ['طرق الدفع', 'المفعّلة تظهر في شاشة الدفع'],
          ['سياسة الاستخدام', 'المعتمدة قبل تأكيد الطلب'],
        ],
      },
    ],
    link: { href: '/users', label: 'إدارة المستخدمين' },
  },
  {
    id: 'services',
    label: 'الخدمات',
    icon: 'tag',
    description: 'ما يراه الراكب في الشاشة الرئيسية الآن، وما ينتظر الإطلاق.',
    kpis: ({ overview: o, services }) => {
      const active = services.filter((service) => service.active).length;
      return [
        { label: 'خدمات مفعّلة', value: active, icon: 'tag', tone: active > 0 ? 'ok' : 'alert' },
        { label: 'خدمات جاهزة ومعطّلة', value: services.length - active, icon: 'flag' },
        { label: 'منشورات الأخبار', value: o.published_posts, icon: 'message' },
        { label: 'خدمات في الجدول', value: services.length, icon: 'image' },
      ];
    },
    details: [
      {
        title: 'حالة كل خدمة',
        rows: [],
      },
    ],
    link: { href: '/control', label: 'مركز التحكم والإطلاق' },
  },
];

function KpiCard({ kpi }: { kpi: Kpi }) {
  return (
    <div className={cx('kpi', kpi.tone)}>
      <span className="kpi-label">
        <Icon name={kpi.icon} size={14} />
        {kpi.label}
      </span>
      <span className="kpi-value">{kpi.value}</span>
      {kpi.hint ? <span className="kpi-hint">{kpi.hint}</span> : null}
    </div>
  );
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

export default function OverviewPage() {
  const [active, setActive] = useState('operations');
  const { data, loading, error, reload } = useAsync<Dashboard>(loadDashboard, []);
  const tab = useMemo(() => TABS.find((item) => item.id === active) ?? TABS[0], [active]);
  const services = data?.services ?? [];

  return (
    <>
      <div className="section-head">
        <div>
          <h1 style={{ margin: 0, fontSize: 22 }}>لوحة المعلومات</h1>
          <p>كل القيم تُقرأ من قاعدة البيانات — لا رقم ثابت في هذه الصفحة.</p>
        </div>
        <div className="row">
          <Link href="/control" className="btn">
            <Icon name="flag" size={15} /> الإطلاق والإعدادات
          </Link>
        </div>
      </div>

      {error ? <ErrorState message={error} onRetry={reload} /> : null}

      <Panel
        title="مراكز التشغيل"
        description="خمسة مراكز: العمليات، الأسطول، المال، المستخدمون، الخدمات. اختر مركزًا لترى مؤشراته."
      >
        <Tabs items={TABS.map((item) => ({ id: item.id, label: item.label }))} active={active} onChange={setActive} />
        <p style={{ margin: '0 0 12px', fontSize: 12.5, color: 'var(--muted)' }}>{tab.description}</p>

        {loading || !data ? (
          <div className="kpi-grid">
            {[0, 1, 2, 3].map((key) => (
              <div key={key} className="kpi">
                <Skeleton className="h-3 w-24" />
                <Skeleton className="mt-2 h-6 w-16" />
              </div>
            ))}
          </div>
        ) : (
          <>
            <div className="kpi-grid">
              {tab.kpis(data).map((kpi) => (
                <KpiCard key={kpi.label} kpi={kpi} />
              ))}
            </div>

            <div className="accordion">
              {tab.details.map((block) => (
                <Accordion key={block.title} title={block.title}>
                  {block.rows.length === 0 ? (
                    <div className="chip-row">
                      {services.length === 0 ? (
                        <span>لا توجد خدمات في الجدول.</span>
                      ) : (
                        services.map((service) => (
                          <span key={service.code} className={cx('chip', !service.active && 'off')}>
                            {service.name_ar}
                            {service.active ? <Badge tone="ok">مفعّلة</Badge> : <Badge tone="warn">قريبًا</Badge>}
                          </span>
                        ))
                      )}
                    </div>
                  ) : (
                    <table>
                      <tbody>
                        {block.rows.map(([label, value]) => (
                          <tr key={label}>
                            <td style={{ color: 'var(--muted)' }}>{label}</td>
                            <td style={{ fontWeight: 600 }}>{value}</td>
                          </tr>
                        ))}
                      </tbody>
                    </table>
                  )}
                </Accordion>
              ))}
              <Link href={tab.link.href} className="ghost" style={{ alignSelf: 'flex-start' }}>
                {tab.link.label}
              </Link>
            </div>
          </>
        )}
      </Panel>

      <div className="split-2" style={{ marginTop: 14 }}>
        <Panel title="آخر الرحلات" description="أحدث ست رحلات دخلت النظام.">
          {loading ? (
            <Skeleton className="h-24 w-full" />
          ) : (data?.trips.length ?? 0) === 0 ? (
            <EmptyState title="لا توجد رحلات بعد" message="ستظهر أول رحلة هنا بمجرد قبول كابتن لطلب." />
          ) : (
            <table>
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
                    <td style={{ direction: 'ltr', fontFamily: 'monospace', fontSize: 11 }}>
                      {trip.id.slice(0, 8)}
                    </td>
                    <td>{money(Number(trip.final_price ?? 0))}</td>
                    <td>{money(Number(trip.commission_amount ?? 0))}</td>
                    <td>{date(trip.completed_at)}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          )}
        </Panel>

        <Panel title="تحتاج قرارك" description="كل بند هنا يفتح الصفحة التي تُغلقه.">
          <div style={{ display: 'grid', gap: 6 }}>
            {[
              { label: 'إيداعات معلّقة', value: data?.overview.pending_topups ?? 0, href: '/payments' },
              { label: 'سحوبات معلّقة', value: data?.overview.pending_withdrawals ?? 0, href: '/payments' },
              { label: 'وثائق كباتن', value: data?.overview.pending_docs ?? 0, href: '/documents' },
              { label: 'شكاوى مفتوحة', value: data?.overview.open_complaints ?? 0, href: '/complaints' },
            ].map((row) => (
              <Link key={row.label} href={row.href} className="menu-row" style={{ paddingInline: 0 }}>
                <span>{row.label}</span>
                <strong style={{ color: row.value > 0 ? 'var(--danger)' : 'var(--muted)' }}>{row.value}</strong>
              </Link>
            ))}
          </div>
        </Panel>
      </div>
    </>
  );
}
