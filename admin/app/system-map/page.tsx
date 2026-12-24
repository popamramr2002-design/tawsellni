'use client';

import { useCallback, useEffect, useMemo, useState } from 'react';
import Link from 'next/link';
import generated from '@/lib/system-map.generated.json';
import { TABLE_GLOSSARY } from '@/lib/system-map-glossary';
import { getSupabase } from '@/lib/supabase';
import { dateTime, number } from '@/lib/format';
import { Badge, EmptyState, PageHeader, Panel, Skeleton, Tabs } from '@/components/kit';
import { Notice } from '@/components/ui';

/**
 * خريطة النظام — what the program is made of, and where each number comes from.
 *
 * The list of tables and the table→screen links are read from
 * `lib/system-map.generated.json`, which `scripts/build-system-map.mjs` builds
 * from the app's own code and migrations. Nothing on this page is typed by hand:
 * a hand-maintained map drifts, and a drifted map answers "where does this come
 * from" with the wrong file.
 *
 * The row counts are the only live part, and they are live on purpose: a count
 * in a committed file is wrong the moment somebody places an order. A table the
 * panel cannot count says so, with the reason, instead of printing 0.
 */

type Reader = {
  file: string;
  feature: string;
  screen: boolean;
  screens: string[];
  dynamic?: string[];
};
type TableRow = {
  name: string;
  kind: 'table' | 'view';
  migration: string;
  readers: Reader[];
  screenCount: number;
  directScreenCount: number;
  screensReading: string[];
};
type ScreenRow = {
  file: string;
  feature: string;
  name: string;
  tables: string[];
  rpcs: string[];
  files: number;
};
type RpcRow = { name: string; callers: string[] };

const MAP = generated as unknown as {
  generatedAt: string;
  sources: { dartFiles: number; migrations: number };
  totals: {
    tables: number;
    views: number;
    readByNoScreen: number;
    missingFromSchema: number;
    screens: number;
    rpcs: number;
  };
  tables: TableRow[];
  screens: ScreenRow[];
  rpcs: RpcRow[];
  missingFromSchema: string[];
  dynamicReads: { file: string; variables: string[] }[];
};

/** One Arabic name per app feature, so a path reads as a place, not a folder. */
const FEATURE_LABEL: Record<string, string> = {
  core: 'النواة المشتركة',
  auth: 'الدخول والتسجيل',
  home: 'الرئيسية',
  navigation: 'التنقل',
  rides: 'المشاوير',
  rider_orders: 'طلبات الراكب',
  captain: 'الكابتن',
  shipping: 'الشحن والطرود',
  tracking: 'التتبع',
  kitchens: 'المطابخ البيتية',
  market: 'ماركت طازة',
  grocery: 'طازة',
  school: 'مشوار المدرسة',
  handyman: 'الصنايعي',
  wallet: 'المحفظة',
  profile: 'الملف الشخصي',
  support: 'الدعم',
  safety: 'الأمان',
  fraud: 'مكافحة الغش',
  news: 'الأخبار',
  guide: 'الدليل',
  design: 'التصميم',
  docs: 'المستندات',
  vehicles: 'المركبات',
  admin: 'الإدارة',
  setup: 'التهيئة',
  _placeholders: 'شاشات مؤقتة',
  l10n: 'الترجمة',
  app: 'التطبيق',
};

const featureLabel = (key: string): string => FEATURE_LABEL[key] ?? key;

type CountState =
  | { status: 'idle' }
  | { status: 'loading' }
  | { status: 'done'; count: number }
  | { status: 'denied'; reason: string }
  | { status: 'missing' };

/** The Arabic sentence for a PostgREST failure, never a raw driver string. */
const reasonFor = (code: string | undefined, message: string): string => {
  if (code === '42501') return 'الصلاحية الحالية ممنوعة من الجدول';
  if (code === 'PGRST205') return 'الجدول مش موجود في القاعدة';
  if (code === '42P01') return 'الجدول مش موجود في القاعدة';
  if (/permission denied/i.test(message)) return 'الصلاحية الحالية ممنوعة من الجدول';
  return message || 'الطلب فشل';
};

export default function SystemMapPage() {
  const [tab, setTab] = useState<'tables' | 'screens' | 'functions'>('tables');
  const [counts, setCounts] = useState<Record<string, CountState>>({});
  const [search, setSearch] = useState('');
  const [onlyGaps, setOnlyGaps] = useState(false);
  const [openTable, setOpenTable] = useState<string | null>(null);
  const [openScreen, setOpenScreen] = useState<string | null>(null);
  const [counting, setCounting] = useState(false);

  const loadCounts = useCallback(async () => {
    const sb = getSupabase();
    if (!sb) return;
    setCounting(true);
    const names = MAP.tables.map((t) => t.name);
    setCounts(Object.fromEntries(names.map((n) => [n, { status: 'loading' } as CountState])));

    // Eight at a time: 91 counts fired at once make the database queue them and
    // the page look broken for ten seconds.
    const queue = [...names];
    const worker = async () => {
      for (;;) {
        const name = queue.shift();
        if (!name) return;
        const { count, error } = await sb.from(name).select('*', { count: 'exact', head: true });
        setCounts((prev) => ({
          ...prev,
          [name]: error
            ? error.code === 'PGRST205' || error.code === '42P01'
              ? { status: 'missing' }
              : { status: 'denied', reason: reasonFor(error.code, error.message) }
            : { status: 'done', count: count ?? 0 },
        }));
      }
    };
    await Promise.all([worker(), worker(), worker(), worker(), worker(), worker(), worker(), worker()]);
    setCounting(false);
  }, []);

  useEffect(() => {
    void loadCounts();
  }, [loadCounts]);

  const glossary = TABLE_GLOSSARY as Record<string, string>;
  const unglossed = useMemo(() => MAP.tables.filter((t) => !glossary[t.name]), [glossary]);

  const visibleTables = useMemo(() => {
    const q = search.trim().toLowerCase();
    return MAP.tables.filter((t) => {
      if (onlyGaps && t.screenCount > 0) return false;
      if (!q) return true;
      return (
        t.name.includes(q) ||
        (glossary[t.name] ?? '').includes(q) ||
        t.readers.some((r) => r.file.toLowerCase().includes(q))
      );
    });
  }, [search, onlyGaps, glossary]);

  const visibleScreens = useMemo(() => {
    const q = search.trim().toLowerCase();
    if (!q) return MAP.screens;
    return MAP.screens.filter(
      (s) => s.file.toLowerCase().includes(q) || featureLabel(s.feature).includes(q),
    );
  }, [search]);

  const screensByFeature = useMemo(() => {
    const out: Record<string, ScreenRow[]> = {};
    for (const s of visibleScreens) (out[s.feature] ??= []).push(s);
    return out;
  }, [visibleScreens]);

  const countLabel = (name: string) => {
    const state = counts[name];
    if (!state || state.status === 'idle' || state.status === 'loading') {
      return <Skeleton className="h-4 w-12" />;
    }
    if (state.status === 'done') return <span className="num">{number(state.count)}</span>;
    if (state.status === 'missing') return <Badge tone="danger">مش موجود في القاعدة</Badge>;
    return (
      <span title={state.reason} style={{ color: 'var(--muted)', fontSize: 'var(--fs-xs)' }}>
        مش قادر أعدّه
      </span>
    );
  };

  return (
    <>
      <PageHeader
        title="خريطة النظام"
        subtitle="كل جدول في القاعدة، عدد صفوفه، والشاشة اللي بتقرأه. الخريطة متولّدة من كود التطبيق نفسه، والأعداد بتتقرأ لايف من القاعدة."
        actions={
          <button type="button" className="btn btn-ghost" onClick={() => void loadCounts()} disabled={counting}>
            {counting ? 'بيعدّ…' : 'تحديث الأعداد'}
          </button>
        }
        meta={
          <>
            <Badge tone="neutral">
              اتولّدت {dateTime(MAP.generatedAt)}
            </Badge>
            <Badge tone="neutral">
              من {number(MAP.sources.dartFiles)} ملف Dart و{number(MAP.sources.migrations)} ملف ترحيل
            </Badge>
          </>
        }
      />

      <div className="kpi-grid">
        <div className="kpi">
          <span className="kpi-label">جداول</span>
          <span className="kpi-value">{number(MAP.totals.tables)}</span>
          <span className="kpi-hint">{number(MAP.totals.views)} عرض (view) كمان</span>
        </div>
        <div className="kpi">
          <span className="kpi-label">شاشات في التطبيق</span>
          <span className="kpi-value">{number(MAP.totals.screens)}</span>
        </div>
        <div className="kpi">
          <span className="kpi-label">دوال في القاعدة</span>
          <span className="kpi-value">{number(MAP.totals.rpcs)}</span>
          <span className="kpi-hint">اللي التطبيق بينادي عليها</span>
        </div>
        <div className={`kpi ${MAP.totals.readByNoScreen > 0 ? 'alert' : 'ok'}`}>
          <span className="kpi-label">جداول مفيش شاشة بتقرأها</span>
          <span className="kpi-value">{number(MAP.totals.readByNoScreen)}</span>
          <span className="kpi-hint">بتتكتب من الدوال أو من لوحة الإدارة</span>
        </div>
        <div className={`kpi ${unglossed.length > 0 ? 'alert' : 'ok'}`}>
          <span className="kpi-label">جداول من غير شرح بالعربي</span>
          <span className="kpi-value">{number(unglossed.length)}</span>
          <span className="kpi-hint">محتاجة سطر في lib/system-map-glossary.ts</span>
        </div>
      </div>

      {MAP.missingFromSchema.length > 0 ? (
        <Notice tone="error">
          الكود بيطلب جداول مش موجودة في الترحيلات: {MAP.missingFromSchema.join('، ')} — الطلب عليها
          هيرجع خطأ من القاعدة.
        </Notice>
      ) : null}

      <Tabs
        items={[
          { id: 'tables', label: 'بالجدول', count: MAP.tables.length },
          { id: 'screens', label: 'بالشاشة', count: MAP.screens.length },
          { id: 'functions', label: 'الدوال', count: MAP.rpcs.length },
        ]}
        active={tab}
        onChange={(id) => setTab(id as typeof tab)}
      />

      <Panel>
        {tab !== 'functions' ? (
          <div className="row" style={{ gap: 8, alignItems: 'center', marginBottom: 10 }}>
            <input
              type="search"
              className="input"
              placeholder={tab === 'tables' ? 'ابحث باسم الجدول أو الشرح أو الملف…' : 'ابحث بالشاشة أو القسم…'}
              value={search}
              onChange={(e) => setSearch(e.target.value)}
              aria-label="بحث"
              style={{ maxWidth: 380 }}
            />
            {tab === 'tables' ? (
              <label className="row" style={{ gap: 6, fontSize: 'var(--fs-sm)' }}>
                <input
                  type="checkbox"
                  checked={onlyGaps}
                  onChange={(e) => setOnlyGaps(e.target.checked)}
                />
                اللي مفيش شاشة بتقرأه بس
              </label>
            ) : null}
          </div>
        ) : null}

        {tab === 'tables' ? (
          visibleTables.length === 0 ? (
            <EmptyState icon="🔎" title="مفيش نتائج" message="جرّب كلمة تانية." />
          ) : (
            <div className="table-wrap">
              <table className="table">
                <thead>
                  <tr>
                    <th>الجدول</th>
                    <th>الصفوف</th>
                    <th>بيقرأه من الكود</th>
                    <th>شاشات</th>
                  </tr>
                </thead>
                <tbody>
                  {visibleTables.map((t) => {
                    const features = [...new Set(t.readers.map((r) => r.feature))];
                    const open = openTable === t.name;
                    return (
                      <tr key={t.name} className={open ? 'row-new' : undefined}>
                        <td data-label="الجدول">
                          <button
                            type="button"
                            className="btn-link"
                            onClick={() => setOpenTable(open ? null : t.name)}
                            aria-expanded={open}
                            style={{ textAlign: 'right' }}
                          >
                            <span className="mono">{t.name}</span>
                          </button>
                          <div style={{ fontSize: 'var(--fs-xs)', color: 'var(--muted)' }}>
                            {glossary[t.name] ?? <Badge tone="warn">بلا شرح</Badge>}
                            {t.kind === 'view' ? ' · عرض' : ''}
                          </div>
                          {open ? (
                            <div style={{ marginTop: 6, fontSize: 'var(--fs-xs)', lineHeight: 1.8 }}>
                              <div style={{ color: 'var(--muted)' }}>
                                معرّف في {t.migration}
                              </div>
                              {t.readers.length === 0 ? (
                                <div>مفيش ملف في التطبيق بيقرأ الجدول ده مباشرة.</div>
                              ) : (
                                t.readers.map((r) => (
                                  <div key={r.file}>
                                    <span className="mono">{r.file}</span>
                                    {r.dynamic && r.dynamic.length > 0 ? (
                                      <span style={{ color: 'var(--muted)' }}>
                                        {' '}
                                        (اسم الجدول متغيّر: {r.dynamic.join('، ')})
                                      </span>
                                    ) : null}
                                  </div>
                                ))
                              )}
                            </div>
                          ) : null}
                        </td>
                        <td data-label="الصفوف">{countLabel(t.name)}</td>
                        <td data-label="بيقرأه من الكود">
                          {t.readers.length === 0 ? (
                            <span style={{ color: 'var(--muted)' }}>—</span>
                          ) : (
                            <span className="chip-row">
                              {features.slice(0, 3).map((f) => (
                                <span className="chip" key={f}>
                                  {featureLabel(f)}
                                </span>
                              ))}
                              {features.length > 3 ? (
                                <span className="chip">+{features.length - 3}</span>
                              ) : null}
                            </span>
                          )}
                        </td>
                        <td data-label="شاشات">
                          {t.screenCount === 0 ? (
                            <Badge tone="warn">مفيش</Badge>
                          ) : (
                            <span className="num" title={`${t.directScreenCount} شاشة بتقرأه مباشرة`}>
                              {number(t.screenCount)}
                            </span>
                          )}
                        </td>
                      </tr>
                    );
                  })}
                </tbody>
              </table>
            </div>
          )
        ) : null}

        {tab === 'screens' ? (
          visibleScreens.length === 0 ? (
            <EmptyState icon="🔎" title="مفيش نتائج" message="جرّب كلمة تانية." />
          ) : (
            Object.entries(screensByFeature)
              .sort((a, b) => a[0].localeCompare(b[0]))
              .map(([feature, rows]) => (
                <section key={feature} style={{ marginBottom: 18 }}>
                  <h2 style={{ fontSize: 'var(--fs-md)', margin: '0 0 6px' }}>
                    {featureLabel(feature)}{' '}
                    <span style={{ color: 'var(--muted)', fontSize: 'var(--fs-sm)' }}>
                      ({number(rows.length)} شاشة)
                    </span>
                  </h2>
                  <div className="table-wrap">
                    <table className="table">
                      <thead>
                        <tr>
                          <th>الشاشة</th>
                          <th>جداول بتقرأها</th>
                          <th>دوال</th>
                        </tr>
                      </thead>
                      <tbody>
                        {rows.map((s) => {
                          const open = openScreen === s.file;
                          return (
                            <tr key={s.file}>
                              <td data-label="الشاشة">
                                <button
                                  type="button"
                                  className="btn-link mono"
                                  onClick={() => setOpenScreen(open ? null : s.file)}
                                  aria-expanded={open}
                                  style={{ textAlign: 'right' }}
                                >
                                  {s.name}
                                </button>
                                <div style={{ fontSize: 'var(--fs-xs)', color: 'var(--muted)' }}>
                                  {s.file}
                                </div>
                                {open ? (
                                  <div className="mono" style={{ fontSize: 'var(--fs-xs)', marginTop: 4 }}>
                                    {s.tables.length > 0 ? s.tables.join(' · ') : 'مفيش جداول مباشرة'}
                                  </div>
                                ) : null}
                              </td>
                              <td data-label="جداول">
                                <span className="num">{number(s.tables.length)}</span>
                              </td>
                              <td data-label="دوال">
                                {s.rpcs.length === 0 ? (
                                  <span style={{ color: 'var(--muted)' }}>—</span>
                                ) : (
                                  <span className="num">{number(s.rpcs.length)}</span>
                                )}
                              </td>
                            </tr>
                          );
                        })}
                      </tbody>
                    </table>
                  </div>
                </section>
              ))
          )
        ) : null}

        {tab === 'functions' ? (
          <div className="table-wrap">
            <table className="table">
              <thead>
                <tr>
                  <th>الدالة</th>
                  <th>بتتنادى من</th>
                </tr>
              </thead>
              <tbody>
                {MAP.rpcs.map((r) => (
                  <tr key={r.name}>
                    <td data-label="الدالة" className="mono">
                      {r.name}
                    </td>
                    <td data-label="بتتنادى من" style={{ fontSize: 'var(--fs-xs)' }}>
                      {r.callers.map((c) => (
                        <div key={c} className="mono">
                          {c}
                        </div>
                      ))}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        ) : null}
      </Panel>

      {MAP.dynamicReads.length > 0 ? (
        <Panel
          title="قراءات باسم متغيّر"
          description="ملفات بتفتح جدول باسم متغيّر، فالخريطة مش بتقدر تربطها بجدول معيّن. مسجّلة هنا عشان ما تبقاش مخفية."
        >
          <ul style={{ margin: 0, paddingInlineStart: 18, fontSize: 'var(--fs-sm)', lineHeight: 1.9 }}>
            {MAP.dynamicReads.map((d) => (
              <li key={d.file}>
                <span className="mono">{d.file}</span> — {d.variables.join('، ')}
              </li>
            ))}
          </ul>
        </Panel>
      ) : null}

      <p style={{ fontSize: 'var(--fs-xs)', color: 'var(--muted)' }}>
        قائمة الجداول متولّدة من ملفات الترحيل في المستودع. جدول اتعمل بإيد في لوحة Supabase ومش في
        الترحيلات مش هيظهر هنا —{' '}
        <Link href="/health" className="btn-link">
          صحة الخادم
        </Link>{' '}
        بتقول لو القاعدة شغالة.
      </p>
    </>
  );
}
