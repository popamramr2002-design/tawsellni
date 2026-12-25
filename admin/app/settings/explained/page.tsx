'use client';

import { useCallback, useEffect, useMemo, useState } from 'react';
import Link from 'next/link';
import generated from '@/lib/system-map.generated.json';
import { SETTINGS_CATALOGUE, type SettingDoc } from '@/lib/settings-catalogue';
import { getSupabase } from '@/lib/supabase';
import { dateTime, number } from '@/lib/format';
import {
  Badge,
  EmptyState,
  ErrorState,
  KpiGrid,
  KpiTile,
  KvPanel,
  KvRow,
  PageHeader,
  SectionHead,
  Skeleton,
} from '@/components/kit';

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

/** The value the app falls back to when a key has no row, from the app's own settings file. */
const BUILT_IN_DEFAULTS: Record<string, string> = {
  number_system: '12345 (لاتيني)',
  service_fees: 'مفيش رسوم خدمة — صفر لكل خدمة',
  shipment_addons: 'مفيش إضافات شحن مسجّلة',
};

type ReadState = { readByApp: boolean; readBySql: boolean; mentioned: boolean };

const unitFor = (key: string): string | undefined => {
  if (/_minutes$/.test(key)) return 'دقيقة';
  if (/_seconds$/.test(key)) return 'ثانية';
  if (/_hours$/.test(key)) return 'ساعة';
  if (/_days$/.test(key)) return 'يوم';
  if (/_percent$|^commission_|_pct$/.test(key)) return '%';
  return undefined;
};

/** Who reads this key, as one chip in the value column. */
const ReadChip = ({ read }: { read: ReadState }) => {
  if (read.readByApp) return <Badge tone="neutral">التطبيق بيقراها</Badge>;
  if (read.readBySql) return <Badge tone="neutral">الداتا بتقراها</Badge>;
  if (read.mentioned) return <Badge tone="warn">مذكورة بس</Badge>;
  return <Badge tone="danger">مفيش حاجة بتقراها</Badge>;
};

/**
 * One setting as a row: name and what it does on the reading side, the value at
 * the far end with its unit, the key as the quietest line. A structured value is
 * a count that opens into rows of its own — the page never prints a payload.
 */
const SettingRowView = ({
  row,
  doc,
  read,
  open,
  onToggle,
}: {
  row: SettingRow;
  doc: SettingDoc | undefined;
  read: ReadState;
  open: boolean;
  onToggle: () => void;
}) => {
  const label = doc?.label ?? row.label_ar ?? row.key;
  const view = viewValue(row.value);
  const note = doc
    ? `${doc.meaning} لو غيّرته: ${doc.effect}`
    : 'مفيش شرح للمفتاح ده — محدش يعرف آمن إنه يتغيّر ولا لأ.';
  const chips = (
    <>
      <ReadChip read={read} />
      {row.is_public ? null : <Badge tone="warn">مقفولة على الأدمن</Badge>}
      {view.detail.length > 0 ? (
        <button type="button" className="btn btn-ghost btn-sm" onClick={onToggle}>
          {open ? 'اقفل' : 'التفاصيل'}
        </button>
      ) : null}
    </>
  );
  return (
    <>
      <KvRow
        label={label}
        note={note}
        keyName={row.key}
        value={view.text}
        unit={unitFor(row.key)}
        action={chips}
      />
      {open
        ? view.detail.map((line) => (
            <KvRow key={`${row.key}-${line.label}`} label={line.label} value={line.value} />
          ))
        : null}
    </>
  );
};

export default function SettingsExplainedPage() {
  const [rows, setRows] = useState<SettingRow[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [search, setSearch] = useState('');
  const [openKey, setOpenKey] = useState<string | null>(null);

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
        <Skeleton className="h-32 w-full" />
      </>
    );
  }

  const shown = rows.filter(matches).length;

  return (
    <>
      <PageHeader
        title="شرح الإعدادات"
        subtitle="كل مفتاح: اسمه بالعربي، بيعمل إيه، وقيمته دلوقتي. القيم بتتعدّل من «كل المفاتيح (متقدّم)»."
        actions={
          <Link href="/settings/app" className="btn btn-ghost">
            تعديل القيم
          </Link>
        }
      />

      {error ? <ErrorState message={error} onRetry={() => void load()} /> : null}

      <KpiGrid>
        <KpiTile
          label="إعدادات بلا شرح"
          value={number(undocumented.length)}
          hint="مفتاح من غير معنى مكتوب — محدش يقدر يلمسها بأمان"
          warn={undocumented.length > 0}
        />
        <KpiTile
          label="إعدادات مشروحة"
          value={number(rows.length - undocumented.length)}
          hint={`من ${number(rows.length)} مفتاح`}
        />
        <KpiTile
          label="التطبيق بيقراها ومش في الجدول"
          value={number(missingRows.length)}
          hint="شغّالة على الافتراضي"
          warn={missingRows.length > 0}
        />
        <KpiTile
          label="مذكورة ومحدش بيقراها"
          value={number(intentOnly.length + dead.length)}
          hint={`${number(intentOnly.length)} مذكورة في migration · ${number(dead.length)} مش مذكورة خالص`}
          warn={intentOnly.length + dead.length > 0}
        />
      </KpiGrid>

      {missingRows.length > 0 ? (
        <>
          <SectionHead
            title="التطبيق بيقراها ومش موجودة في الجدول"
            hint="الكود بيدوّر على المفتاح، مش لاقيه، فبيستخدم القيمة اللي جوه التطبيق. مفيش شاشة تقدر تغيّرها."
          />
          <KvPanel>
            {missingRows.map((k) => (
              <KvRow
                key={k.key}
                label={catalogue[k.key]?.label ?? k.key}
                note={`${catalogue[k.key]?.meaning ?? 'مفيش شرح للمفتاح ده.'} · الافتراضي الشغّال: ${
                  BUILT_IN_DEFAULTS[k.key] ?? 'جوه التطبيق'
                }`}
                keyName={k.key}
                value="افتراضي"
                action={<Badge tone="danger">مش في الجدول</Badge>}
              />
            ))}
          </KvPanel>
        </>
      ) : null}

      <SectionHead
        title="كل الإعدادات"
        hint="مجمّعة بالمهمة مش بالمفتاح — تلاقي اللي بتدوّر عليه في مجموعته."
      />
      <input
        type="search"
        className="input"
        placeholder="ابحث بالاسم العربي أو بالمفتاح…"
        value={search}
        onChange={(e) => setSearch(e.target.value)}
        aria-label="بحث في شرح الإعدادات"
      />

      {shown === 0 ? (
        <EmptyState icon="🔎" title="مفيش نتائج" message="جرّب كلمة تانية، أو ابحث باسم المفتاح." />
      ) : (
        GROUPS.map((group) => {
          const list = byGroup[group.id] ?? [];
          if (list.length === 0) return null;
          return (
            <section key={group.id}>
              <SectionHead title={`${group.label} (${number(list.length)})`} hint={group.hint} />
              <KvPanel>
                {list.map((row) => (
                  <SettingRowView
                    key={row.key}
                    row={row}
                    doc={catalogue[row.key]}
                    read={{
                      readByApp: appKeys.has(row.key),
                      readBySql: sqlReadKeys.has(row.key),
                      mentioned: sqlLiterals.has(row.key),
                    }}
                    open={openKey === row.key}
                    onToggle={() => setOpenKey((k) => (k === row.key ? null : row.key))}
                  />
                ))}
              </KvPanel>
            </section>
          );
        })
      )}
    </>
  );
}
