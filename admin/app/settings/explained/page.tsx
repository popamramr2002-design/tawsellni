'use client';

import { useCallback, useEffect, useMemo, useState } from 'react';
import Link from 'next/link';
import generated from '@/lib/system-map.generated.json';
import { SETTINGS_CATALOGUE, type SettingDoc } from '@/lib/settings-catalogue';
import { getSupabase } from '@/lib/supabase';
import { dateTime, number } from '@/lib/format';
import { Badge, EmptyState, ErrorState, PageHeader, Panel, Skeleton } from '@/components/kit';
import { Notice } from '@/components/ui';

/**
 * الإعدادات — كل مفتاح، وشرحه.
 *
 * `/settings/app` edits the keys. This page answers the question that comes
 * first: what does this key do, and what changes if I move it? The answer lives
 * in `lib/settings-catalogue.ts`, and every key without an entry is collected
 * into «إعدادات بلا شرح» at the top — that list is the deliverable, because it is
 * the list of settings nobody can safely touch.
 *
 * The other list that matters is «التطبيق بيقراها ومش في الجدول»: keys the app
 * reads that have no row in `app_settings`. The app falls back to a built-in
 * default for those, so the panel shows the default and says so, instead of
 * pretending the value is editable.
 */

type SettingRow = {
  key: string;
  value: unknown;
  value_type: string;
  category: string | null;
  label_ar: string | null;
  description_ar: string | null;
  is_public: boolean | null;
  min_value: number | null;
  max_value: number | null;
  updated_at: string | null;
};

const CATEGORY_LABEL: Record<string, string> = {
  commission: 'العمولة',
  pricing: 'التسعير',
  cancellation: 'الإلغاء',
  wallet: 'المحفظة',
  dispatch: 'التوزيع',
  captain: 'الكابتن',
  insurance: 'التأمين',
  payment: 'الدفع',
  food: 'الأكل البيتي',
  tutoring: 'الدروس',
  trip: 'الرحلة',
  refund: 'الاسترداد',
  zones: 'المناطق',
  general: 'عام',
};

/** القيمة اللي التطبيق بيستخدمها لما مفيش صف — من ملفات الإعدادات في التطبيق. */
const BUILT_IN_DEFAULTS: Record<string, string> = {
  number_system: '12345 (لاتيني)',
  service_fees: 'مفيش رسوم خدمة — صفر لكل خدمة',
  shipment_addons: 'مفيش إضافات شحن مسجّلة',
};

const showValue = (row: SettingRow): string => {
  const { value, value_type: type } = row;
  if (value === null || value === undefined) return '—';
  if (type === 'boolean') return value ? 'مفعّل' : 'مقفول';
  if (type === 'json') {
    const text = JSON.stringify(value);
    return text.length > 120 ? `${text.slice(0, 120)}…` : text;
  }
  if (typeof value === 'object') return JSON.stringify(value);
  return String(value);
};

/** One key: what it is, what it controls, and its value. */
const SettingCard = ({ row, catalogue }: { row: SettingRow; catalogue: Record<string, SettingDoc> }) => {
    const doc = catalogue[row.key];
    const label = doc?.label ?? row.label_ar ?? row.key;
    return (
      <section className="card setting-card">
        <div className="setting-row">
          <div className="setting-label">
            <div className="setting-title">
              <strong>{label}</strong>
              {row.is_public ? (
                <Badge tone="neutral">التطبيق بيقراها</Badge>
              ) : (
                <Badge tone="warn">مقفولة على الأدمن</Badge>
              )}
            </div>
            {doc ? <p className="setting-desc">{doc.meaning}</p> : null}
            {doc ? (
              <p className="setting-desc" style={{ color: 'var(--fg)' }}>
                <strong>لو غيّرته: </strong>
                {doc.effect}
              </p>
            ) : (
              <p className="setting-desc" style={{ color: 'var(--danger)' }}>
                مفيش شرح لهذا المفتاح. محدش يعرف آمن إنه يتغيّر ولا لأ — يتضاف سطر في
                lib/settings-catalogue.ts الأول.
              </p>
            )}
            <code className="setting-key" style={{ overflowWrap: 'anywhere' }}>
              {row.key}
            </code>
          </div>
          <div className="setting-control">
            <div className="setting-number">
              <span style={{ fontSize: 'var(--fs-lg)' }} className="mono">
                {showValue(row)}
              </span>
            </div>
            <span className="setting-range">
              {row.value_type}
              {row.min_value != null || row.max_value != null
                ? ` · من ${row.min_value ?? '—'} إلى ${row.max_value ?? '—'}`
                : ''}
              {row.updated_at ? ` · آخر تعديل ${dateTime(row.updated_at)}` : ''}
            </span>
          </div>
        </div>
      </section>
    );
  };

export default function SettingsExplainedPage() {
  const [rows, setRows] = useState<SettingRow[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [search, setSearch] = useState('');

  const load = useCallback(async () => {
    const sb = getSupabase();
    if (!sb) {
      setError('مفيش اتصال بقاعدة البيانات.');
      setLoading(false);
      return;
    }
    const { data, error: err } = await sb
      .from('app_settings')
      .select(
        'key, value, value_type, category, label_ar, description_ar, is_public, min_value, max_value, updated_at',
      )
      .order('category')
      .order('key');
    if (err) setError(`تعذّر تحميل الإعدادات: ${err.message}`);
    else setRows((data ?? []) as SettingRow[]);
    setLoading(false);
  }, []);

  useEffect(() => {
    void load();
  }, [load]);

  const catalogue = SETTINGS_CATALOGUE;
  const codeKeys = (generated as unknown as { settingsKeys: { key: string; files: string[] }[] })
    .settingsKeys;

  const rowKeys = useMemo(() => new Set(rows.map((r) => r.key)), [rows]);

  const missingRows = useMemo(() => codeKeys.filter((k) => !rowKeys.has(k.key)), [codeKeys, rowKeys]);
  const undocumented = useMemo(() => rows.filter((r) => !catalogue[r.key]), [rows, catalogue]);
  const documented = useMemo(() => rows.filter((r) => catalogue[r.key]), [rows, catalogue]);

  const visible = (list: SettingRow[]) => {
    const q = search.trim();
    if (!q) return list;
    return list.filter((r) => {
      const doc = catalogue[r.key];
      return (
        r.key.includes(q) ||
        (doc?.label ?? r.label_ar ?? '').includes(q) ||
        (doc?.meaning ?? r.description_ar ?? '').includes(q) ||
        (doc?.effect ?? '').includes(q)
      );
    });
  };

  const byCategory = useMemo(() => {
    const out: Record<string, SettingRow[]> = {};
    for (const row of documented) {
      const q = search.trim();
      const doc = catalogue[row.key];
      const matches =
        !q ||
        row.key.includes(q) ||
        (doc?.label ?? row.label_ar ?? '').includes(q) ||
        (doc?.meaning ?? row.description_ar ?? '').includes(q) ||
        (doc?.effect ?? '').includes(q);
      if (!matches) continue;
      const key = row.category ?? 'general';
      (out[key] ??= []).push(row);
    }
    return out;
  }, [documented, search, catalogue]);

  if (loading) {
    return (
      <>
        <PageHeader title="شرح الإعدادات" subtitle="كل مفتاح في التطبيق ومعناه." />
        <Panel>
          <Skeleton className="h-32 w-full" />
        </Panel>
      </>
    );
  }

  return (
    <>
      <PageHeader
        title="شرح الإعدادات"
        subtitle="كل مفتاح في التطبيق: هو إيه، وبيغيّر إيه لما يتغيّر. القيم بتتعدّل من «إعدادات الواجهة»."
        actions={
          <Link href="/settings/app" className="btn btn-ghost">
            تعديل القيم
          </Link>
        }
        meta={<Badge tone="neutral">{rows.length} مفتاح في الجدول</Badge>}
      />

      {error ? <ErrorState message={error} onRetry={() => void load()} /> : null}

      <div className="kpi-grid">
        <div className="kpi">
          <span className="kpi-label">إعدادات مشروحة</span>
          <span className="kpi-value">{number(documented.length)}</span>
        </div>
        <div className={`kpi ${undocumented.length > 0 ? 'alert' : 'ok'}`}>
          <span className="kpi-label">إعدادات بلا شرح</span>
          <span className="kpi-value">{number(undocumented.length)}</span>
          <span className="kpi-hint">محدش يقدر يلمسها بأمان</span>
        </div>
        <div className={`kpi ${missingRows.length > 0 ? 'alert' : 'ok'}`}>
          <span className="kpi-label">التطبيق بيقراها ومش في الجدول</span>
          <span className="kpi-value">{number(missingRows.length)}</span>
          <span className="kpi-hint">التطبيق شغّال على الافتراضي</span>
        </div>
        <div className="kpi">
          <span className="kpi-label">مفاتيح بيقراها التطبيق</span>
          <span className="kpi-value">{number(codeKeys.length)}</span>
        </div>
      </div>

      {missingRows.length > 0 ? (
        <Panel
          title="التطبيق بيقراها ومش موجودة في الجدول"
          description="الكود بيدوّر على المفتاح ده في app_settings، مش لاقيه، فبيستخدم القيمة اللي جوه التطبيق. مفيش شاشة تقدر تغيّرها."
        >
          {missingRows.map((k) => (
            <div key={k.key} className="card setting-card">
              <div className="setting-row">
                <div className="setting-label">
                  <div className="setting-title">
                    <strong>{catalogue[k.key]?.label ?? k.key}</strong>
                    <Badge tone="danger">مش في الجدول</Badge>
                  </div>
                  {catalogue[k.key] ? (
                    <>
                      <p className="setting-desc">{catalogue[k.key].meaning}</p>
                      <p className="setting-desc" style={{ color: 'var(--fg)' }}>
                        <strong>لو غيّرته: </strong>
                        {catalogue[k.key].effect}
                      </p>
                    </>
                  ) : null}
                  <code className="setting-key" style={{ overflowWrap: 'anywhere' }}>
                    {k.key}
                  </code>
                  <p className="setting-range" style={{ overflowWrap: 'anywhere' }}>
                    بيتقرأ في: {k.files.join('، ')}
                  </p>
                </div>
                <div className="setting-control">
                  <div className="setting-number">
                    <span className="mono" style={{ fontSize: 'var(--fs-lg)' }}>
                      {BUILT_IN_DEFAULTS[k.key] ?? 'قيمة افتراضية جوه التطبيق'}
                    </span>
                  </div>
                  <span className="setting-range">الافتراضي الشغّال دلوقتي</span>
                </div>
              </div>
            </div>
          ))}
        </Panel>
      ) : null}

      {undocumented.length > 0 ? (
        <Panel
          title="إعدادات بلا شرح"
          description="مفاتيح موجودة في الجدول ومفيش سطر بيقول بتتحكم في إيه. دي أخطر قايمة في الصفحة."
        >
          <Notice tone="warn">
            <span style={{ overflowWrap: 'anywhere' }}>
              {number(undocumented.length)} مفتاح من غير شرح:{' '}
              {undocumented.map((r) => r.key).join('، ')}
            </span>
          </Notice>
          {visible(undocumented).map((row) => (
            <SettingCard key={row.key} row={row} catalogue={catalogue} />
          ))}
        </Panel>
      ) : (
        <Notice tone="ok">كل مفتاح في الجدول له شرح.</Notice>
      )}

      <Panel title="كل الإعدادات" description="مجمّعة بنفس أقسام شاشة التعديل.">
        <input
          type="search"
          className="input"
          placeholder="ابحث بالاسم أو الشرح…"
          value={search}
          onChange={(e) => setSearch(e.target.value)}
          aria-label="بحث في شرح الإعدادات"
          style={{ maxWidth: 360, marginBottom: 12 }}
        />
        {Object.keys(byCategory).length === 0 ? (
          <EmptyState icon="🔎" title="مفيش نتائج" message="جرّب كلمة تانية." />
        ) : (
          Object.entries(byCategory)
            .sort((a, b) => a[0].localeCompare(b[0]))
            .map(([category, list]) => (
              <section key={category} style={{ marginBottom: 16 }}>
                <h2 style={{ fontSize: 'var(--fs-md)', margin: '0 0 6px' }}>
                  {CATEGORY_LABEL[category] ?? category}{' '}
                  <span style={{ color: 'var(--muted)', fontSize: 'var(--fs-sm)' }}>
                    ({number(list.length)})
                  </span>
                </h2>
                {list.map((row) => (
                  <SettingCard key={row.key} row={row} catalogue={catalogue} />
                ))}
              </section>
            ))
        )}
      </Panel>
    </>
  );
}
