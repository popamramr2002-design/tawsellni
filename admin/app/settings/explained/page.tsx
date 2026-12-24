'use client';

import { useCallback, useEffect, useMemo, useState } from 'react';
import Link from 'next/link';
import generated from '@/lib/system-map.generated.json';
import { SETTINGS_CATALOGUE, type SettingDoc } from '@/lib/settings-catalogue';
import { getSupabase } from '@/lib/supabase';
import { dateTime, number } from '@/lib/format';
import { Badge, EmptyState, ErrorState, PageHeader, Panel, Skeleton } from '@/components/kit';

/**
 * الإعدادات — كل مفتاح، وشرحه، وقيمته بالكلام.
 *
 * `/settings/app` edits the keys. This page answers the question that comes
 * first: what does this key do, and what changes if I move it?
 *
 * Two rules shape every row, both of them learned from the owner opening the
 * page on his phone and calling it «غير احترافية»:
 *  - The value is written the way a person says it. `true` is «مفعّل», a list is
 *    «٥ مناطق», and a JSON object is a count with the detail one tap away — the
 *    page never prints a payload.
 *  - A key is only «محدش بيقراها» when nothing reads it: not the app (scanned
 *    from `lib/`) and not a database function (scanned from the migrations).
 *    A setting read only inside SQL is live, and saying otherwise is a lie.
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

type Group = { id: string; label: string; hint: string };

const GROUPS: Group[] = [
  { id: 'money', label: 'الأسعار والعمولات', hint: 'الفلوس: العمولة، السعر، الرسوم، الاسترداد.' },
  { id: 'orders', label: 'الطلبات والمهل', hint: 'الطلب يقعد كام، والكابتن عنده كام، والعميل يلغي امتى.' },
  { id: 'security', label: 'الأمان والدخول', hint: 'الدخول، الأكواد، الصلاحيات.' },
  { id: 'look', label: 'المظهر والأرقام', hint: 'شكل التطبيق والأرقام اللي بتظهر فيه.' },
  { id: 'ops', label: 'التشغيل والخدمات', hint: 'المناطق، المطابخ، المدارس، المحفظة، وباقي التشغيل.' },
];

const groupFor = (key: string): string => {
  if (/^(commission_|price_|base_fare|fare|surge|promo|refund_|insurance|payout|withdrawal|deposit|min_|max_|service_fee|shipment_addon)/.test(key))
    return 'money';
  if (/(_minutes|_seconds|_hours|expiry|offer_|cancel|wait_at_door|booking_rules|countdown)/.test(key))
    return 'orders';
  if (/(otp|auth|security|session|two_factor|2fa|login|password|admin_|role|token)/.test(key))
    return 'security';
  if (/(theme|number_system|service_art|locale|language|shell|color)/.test(key)) return 'look';
  return 'ops';
};

type DetailLine = { label: string; value: string };

const scalar = (v: unknown): string => {
  if (v === null || v === undefined) return '—';
  if (typeof v === 'boolean') return v ? 'مفعّل' : 'متوقف';
  if (typeof v === 'number') return number(v);
  if (typeof v === 'string') return v;
  if (Array.isArray(v)) return `${number(v.length)} عناصر`;
  return 'بيانات';
};

/** The value as a sentence, with the detail kept for the tap. */
const viewValue = (value: unknown): { text: string; detail: DetailLine[] } => {
  if (value === null || value === undefined) return { text: '—', detail: [] };
  if (Array.isArray(value)) {
    const detail = value.map((item, i) => ({
      label: typeof item === 'object' && item && 'name' in (item as Record<string, unknown>)
        ? String((item as Record<string, unknown>).name)
        : `#${number(i + 1)}`,
      value:
        typeof item === 'object' && item
          ? Object.entries(item as Record<string, unknown>)
              .map(([k, v]) => `${k}: ${scalar(v)}`)
              .join(' · ')
          : scalar(item),
    }));
    return { text: `${number(value.length)} عناصر`, detail };
  }
  if (typeof value === 'object') {
    const entries = Object.entries(value as Record<string, unknown>);
    const asRecord = value as Record<string, unknown>;
    const named = typeof asRecord.name === 'string' ? asRecord.name : null;
    return {
      text: named ?? `${number(entries.length)} حقول`,
      detail: entries.map(([k, v]) => ({
        label: k,
        value: typeof v === 'object' && v ? scalar(v) : scalar(v),
      })),
    };
  }
  return { text: scalar(value), detail: [] };
};

const SettingCard = ({
  row,
  doc,
  readByApp,
  readBySql,
  mentioned,
}: {
  row: SettingRow;
  doc: SettingDoc | undefined;
  readByApp: boolean;
  readBySql: boolean;
  mentioned: boolean;
}) => {
  const [open, setOpen] = useState(false);
  const label = doc?.label ?? row.label_ar ?? row.key;
  const view = viewValue(row.value);
  const dead = !readByApp && !readBySql && !mentioned;
  const intentOnly = !readByApp && !readBySql && mentioned;

  return (
    <section className="card setting-card">
      <div className="setting-label">
        <div className="setting-title">
          <strong>{label}</strong>
          {readByApp ? (
            <Badge tone="neutral">التطبيق بيقراها</Badge>
          ) : readBySql ? (
            <Badge tone="neutral">الداتا بتقراها</Badge>
          ) : intentOnly ? (
            <Badge tone="warn">مذكورة بس</Badge>
          ) : (
            <Badge tone="danger">مفيش حاجة بتقراها</Badge>
          )}
          {row.is_public ? null : <Badge tone="warn">مقفولة على الأدمن</Badge>}
        </div>

        {doc ? (
          <p className="setting-desc">{doc.meaning}</p>
        ) : (
          <p className="setting-desc" style={{ color: 'var(--danger)' }}>
            مفيش شرح للمفتاح ده. محدش يعرف آمن إنه يتغيّر ولا لأ.
          </p>
        )}

        <div className="setting-value-line">
          <span className="setting-value">{view.text}</span>
          {view.detail.length > 0 ? (
            <button type="button" className="btn btn-ghost btn-sm" onClick={() => setOpen((v) => !v)}>
              {open ? 'اقفل التفاصيل' : 'التفاصيل'}
            </button>
          ) : null}
          {row.updated_at ? (
            <span className="setting-range">آخر تعديل {dateTime(row.updated_at)}</span>
          ) : null}
        </div>

        {open && view.detail.length > 0 ? (
          <dl className="setting-detail">
            {view.detail.map((line) => (
              <div key={`${line.label}-${line.value}`}>
                <dt>{line.label}</dt>
                <dd>{line.value}</dd>
              </div>
            ))}
          </dl>
        ) : null}

        {doc ? (
          <p className="setting-desc" style={{ color: 'var(--fg)' }}>
            <strong>لو غيّرته: </strong>
            {doc.effect}
          </p>
        ) : null}

        <p className="setting-foot">
          <code className="setting-key">{row.key}</code>
          {readByApp ? <span>بيقراها التطبيق في كوده</span> : null}
          {!readByApp && readBySql ? <span>بتتقرأ من دالة أو سياسة في الداتا</span> : null}
          {!readBySql ? (
            <span style={{ color: 'var(--warn, #B45309)' }}>
              مفيش دالة ولا سياسة في الداتا بتقراها — الشاشة اللي بتقراها هي اللي شغّالة عليها
            </span>
          ) : null}
          {intentOnly ? <span>مذكورة في migration ومفيش حاجة بتتقرأها — متحسبهاش شغّالة</span> : null}
          {dead ? <span>مش مذكورة في كود التطبيق ولا في أي migration</span> : null}
        </p>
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
      .select('key, value, value_type, category, label_ar, description_ar, is_public, min_value, max_value, updated_at')
      .order('key');
    if (err) setError(`تعذّر تحميل الإعدادات: ${err.message}`);
    else setRows((data ?? []) as SettingRow[]);
    setLoading(false);
  }, []);

  useEffect(() => {
    void load();
  }, [load]);

  const catalogue = SETTINGS_CATALOGUE;
  const codeKeys = (generated as unknown as { settingsKeys: { key: string; files: string[] }[] }).settingsKeys;
  const sqlLiterals = useMemo(
    () => new Set((generated as unknown as { sqlLiterals?: string[] }).sqlLiterals ?? []),
    [],
  );
  const sqlReadKeys = useMemo(
    () =>
      new Set(
        ((generated as unknown as { sqlReads?: { key: string }[] }).sqlReads ?? []).map((r) => r.key),
      ),
    [],
  );

  const rowKeys = useMemo(() => new Set(rows.map((r) => r.key)), [rows]);
  const appKeys = useMemo(() => new Set(codeKeys.map((k) => k.key)), [codeKeys]);

  const missingRows = useMemo(() => codeKeys.filter((k) => !rowKeys.has(k.key)), [codeKeys, rowKeys]);
  const undocumented = useMemo(() => rows.filter((r) => !catalogue[r.key]), [rows, catalogue]);
  const dead = useMemo(
    () => rows.filter((r) => !appKeys.has(r.key) && !sqlReadKeys.has(r.key) && !sqlLiterals.has(r.key)),
    [rows, appKeys, sqlReadKeys, sqlLiterals],
  );
  const intentOnly = useMemo(
    () =>
      rows.filter(
        (r) => !appKeys.has(r.key) && !sqlReadKeys.has(r.key) && sqlLiterals.has(r.key),
      ),
    [rows, appKeys, sqlReadKeys, sqlLiterals],
  );

  const q = search.trim();
  const matches = useCallback(
    (row: SettingRow) => {
      if (!q) return true;
      const doc = catalogue[row.key];
      return (
        row.key.includes(q) ||
        (doc?.label ?? row.label_ar ?? '').includes(q) ||
        (doc?.meaning ?? row.description_ar ?? '').includes(q) ||
        (doc?.effect ?? '').includes(q)
      );
    },
    [q, catalogue],
  );

  const byGroup = useMemo(() => {
    const out: Record<string, SettingRow[]> = {};
    for (const row of rows) {
      if (!matches(row)) continue;
      const id = groupFor(row.key);
      (out[id] ??= []).push(row);
    }
    for (const list of Object.values(out)) {
      list.sort((a, b) => {
        const da = catalogue[a.key] ? 0 : 1;
        const db = catalogue[b.key] ? 0 : 1;
        return da - db || a.key.localeCompare(b.key);
      });
    }
    return out;
  }, [rows, matches, catalogue]);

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

  const shown = rows.filter(matches).length;

  return (
    <>
      <PageHeader
        title="شرح الإعدادات"
        subtitle="كل مفتاح: اسمه بالعربي، بيعمل إيه، وقيمته دلوقتي. القيم بتتعدّل من «إعدادات الواجهة»."
        actions={
          <Link href="/settings/app" className="btn btn-ghost">
            تعديل القيم
          </Link>
        }
        meta={<Badge tone="neutral">{number(rows.length)} مفتاح</Badge>}
      />

      {error ? <ErrorState message={error} onRetry={() => void load()} /> : null}

      <div className="kpi-grid">
        <div className="kpi">
          <span className="kpi-label">إعدادات مشروحة</span>
          <span className="kpi-value">{number(rows.length - undocumented.length)}</span>
        </div>
        <div className={`kpi ${undocumented.length > 0 ? 'alert' : 'ok'}`}>
          <span className="kpi-label">إعدادات بلا شرح</span>
          <span className="kpi-value">{number(undocumented.length)}</span>
          <span className="kpi-hint">محدش يقدر يلمسها بأمان</span>
        </div>
        <div className={`kpi ${missingRows.length > 0 ? 'alert' : 'ok'}`}>
          <span className="kpi-label">التطبيق بيقراها ومش في الجدول</span>
          <span className="kpi-value">{number(missingRows.length)}</span>
          <span className="kpi-hint">شغّالة على الافتراضي</span>
        </div>
        <div className={`kpi ${intentOnly.length + dead.length > 0 ? 'alert' : 'ok'}`}>
          <span className="kpi-label">مذكورة ومحدش بيقراها</span>
          <span className="kpi-value">{number(intentOnly.length + dead.length)}</span>
          <span className="kpi-hint">
            {number(intentOnly.length)} مذكورة في migration · {number(dead.length)} مش مذكورة خالص
          </span>
        </div>
      </div>

      {missingRows.length > 0 ? (
        <Panel
          title="التطبيق بيقراها ومش موجودة في الجدول"
          description="الكود بيدوّر على المفتاح ده، مش لاقيه، فبيستخدم القيمة اللي جوه التطبيق. مفيش شاشة تقدر تغيّرها."
        >
          {missingRows.map((k) => (
            <div key={k.key} className="card setting-card">
              <div className="setting-title">
                <strong>{catalogue[k.key]?.label ?? k.key}</strong>
                <Badge tone="danger">مش في الجدول</Badge>
              </div>
              {catalogue[k.key] ? <p className="setting-desc">{catalogue[k.key].meaning}</p> : null}
              <p className="setting-foot">
                <code className="setting-key">{k.key}</code>
                <span>بيتقرأ في {k.files.length} ملف</span>
              </p>
            </div>
          ))}
        </Panel>
      ) : null}

      <Panel
        title="كل الإعدادات"
        description="مجمّعة بالمهمة مش بالمفتاح: تلاقي اللي بتدوّر عليه في مجموعة، والقيمة مكتوبة بالكلام."
      >
        <input
          type="search"
          className="input"
          placeholder="ابحث بالاسم العربي أو بالمفتاح…"
          value={search}
          onChange={(e) => setSearch(e.target.value)}
          aria-label="بحث في شرح الإعدادات"
          style={{ maxWidth: 360, marginBottom: 12 }}
        />
        {shown === 0 ? (
          <EmptyState icon="🔎" title="مفيش نتائج" message="جرّب كلمة تانية، أو ابحث باسم المفتاح." />
        ) : (
          GROUPS.map((group) => {
            const list = byGroup[group.id] ?? [];
            if (list.length === 0) return null;
            return (
              <section key={group.id} style={{ marginBottom: 20 }}>
                <h2 className="setting-group-title">
                  {group.label} <span>({number(list.length)})</span>
                </h2>
                <p className="setting-range" style={{ margin: '0 0 8px' }}>
                  {group.hint}
                </p>
                {list.map((row) => (
                  <SettingCard
                    key={row.key}
                    row={row}
                    doc={catalogue[row.key]}
                    readByApp={appKeys.has(row.key)}
                    readBySql={sqlReadKeys.has(row.key)}
                    mentioned={sqlLiterals.has(row.key)}
                  />
                ))}
              </section>
            );
          })
        )}
      </Panel>
    </>
  );
}
