'use client';

import { useCallback, useEffect, useMemo, useState } from 'react';
import Link from 'next/link';
import { useRouter, useSearchParams } from 'next/navigation';
import { dateTime } from '@/lib/format';
import { getSupabase } from '@/lib/supabase';
import { SETTINGS_CATALOGUE } from '@/lib/settings-catalogue';
import { wiringOf } from '@/lib/settings-wiring';
import { SETTINGS_TABS, tabOf } from '@/lib/settings-tabs';
import { Badge, EmptyState, ErrorState, Modal, PageHeader, Panel, SkeletonTable, Switch } from '@/components/kit';
import { Notice } from '@/components/ui';

type SettingRow = {
  key: string;
  value: unknown;
  value_type: string;
  category: string;
  label_ar: string | null;
  description_ar: string | null;
  min_value: number | null;
  max_value: number | null;
  is_public: boolean;
  updated_at: string;
  updated_by: string | null;
};

type HistoryRow = {
  id: string;
  key: string;
  old_value: unknown;
  new_value: unknown;
  changed_by: string | null;
  changed_at: string;
  note: string | null;
};



const DEFAULTS: Record<string, unknown> = {
  commission_delivery: 12,
  commission_rides: 10,
  commission_craftsman: 8,
  commission_tutoring: 10,
  commission_food: 15,
  base_fare: 1000,
  price_per_km: 500,
  price_per_min: 100,
  min_fare: 2000,
  peak_multiplier: 1.25,
  peak_start_hour: 7,
  peak_end_hour: 10,
  vehicle_class_multiplier: 1,
  service_fee: 0,
  free_cancel_minutes: 5,
  cancel_fee: 0,
  min_withdrawal: 200,
  max_withdrawal_daily: 5000,
  offer_countdown_seconds: 25,
  redistribution_count: 3,
  max_dispatch_distance_km: 10,
  captain_location_validity_seconds: 60,
  min_rating_to_receive: 4,
  insurance_required: false,
  insurance_min_trips: 50,
  insurance_paid_by: 'platform',
  deposit_pct: 20,
  deposit_min: 5000,
  deposit_max: 50000,
  food_delivery_minutes: 45,
  default_lessons: 1,
  captain_ready_minutes_before: 15,
  wait_at_door_minutes: 5,
  payout_delay_days: 7,
  refund_policy_no_show: 'credit',
  payment_mode_delivery: 'full',
  payment_mode_rides: 'full',
  payment_mode_craftsman: 'full',
  payment_mode_tutoring: 'full',
  payment_mode_food: 'full',
};

function unitOf(vt: string, key: string): string {
  if (vt === 'percentage') return '%';
  if (vt === 'duration_seconds') return 'ثانية';
  if (vt === 'money') return 'ج.م';
  if (vt === 'boolean' || vt === 'string' || vt === 'json') return '';
  return 'عدد';
}

/**
 * A json row whose value is a flat object of scalars is a group of settings, not
 * one value. «بيانات التطبيق العامة» holding currency, language, minimum order and
 * the maintenance message as one editable string is a code blob in an operator's
 * hands: one stray brace and the app reads nothing.
 */
type FlatEntry = { name: string; value: string | number | boolean };

function safeParse(text: string): unknown {
  try {
    return JSON.parse(text);
  } catch {
    return null;
  }
}

const isColour = (value: unknown): boolean => typeof value === 'string' && /^#[0-9a-f]{3,8}$/i.test(value);

/** The field names inside a blob, in the operator's words where we have them. */
const FIELD_LABELS: Record<string, string> = {
  currency: 'العملة',
  language: 'اللغة',
  min_order: 'أقل قيمة طلب',
  maintenance_message: 'رسالة وضع الصيانة',
  accent: 'اللون المميز',
  danger: 'لون التحذير',
  primary: 'اللون الأساسي',
  surface: 'لون الخلفية',
  text: 'لون النص',
  muted: 'لون النص الباهت',
  border: 'لون الحدود',
  sms: 'رسائل SMS',
  push: 'إشعارات الموبايل',
  email: 'إيميل',
  enabled: 'مفعّل',
  values: 'القيم',
};

function fieldLabel(name: string): string {
  return FIELD_LABELS[name] ?? name;
}

function flatEntries(value: unknown): FlatEntry[] | null {
  if (!value || typeof value !== 'object' || Array.isArray(value)) return null;
  const entries = Object.entries(value as Record<string, unknown>);
  if (entries.length === 0) return null;
  if (!entries.every(([, item]) => ['string', 'number', 'boolean'].includes(typeof item))) return null;
  return entries.map(([name, item]) => ({ name, value: item as string | number | boolean }));
}

function toNumber(v: unknown): number | null {
  if (typeof v === 'number') return v;
  if (typeof v === 'string') {
    const n = Number(v.replace(/^"|"$/g, ''));
    return Number.isFinite(n) ? n : null;
  }
  return null;
}

function fmt(v: unknown, vt: string): string {
  if (vt === 'boolean') return v ? 'نعم' : 'لا';
  if (vt === 'json') return JSON.stringify(v);
  if (v === null || v === undefined) return '—';
  return String(v);
}

export default function AppSettingsPage() {
  const router = useRouter();
  const searchParams = useSearchParams();
  // A ?section= may still name a category from before the tabs; only a tab id is
  // honoured, and anything else opens the first tab.
  const sectionParam = searchParams.get('section') || '';

  const [rows, setRows] = useState<SettingRow[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [message, setMessage] = useState<string | null>(null);

  // drafts: key -> string
  const [drafts, setDrafts] = useState<Record<string, string>>({});
  const [errors, setErrors] = useState<Record<string, string>>({});

  const [search, setSearch] = useState('');
  const [activeSection, setActiveSection] = useState(
    SETTINGS_TABS.some((tab) => tab.id === sectionParam) ? sectionParam : SETTINGS_TABS[0].id,
  );
  const [busy, setBusy] = useState(false);

  // modal confirm
  const [confirmKey, setConfirmKey] = useState<string | null>(null);
  const [confirmOld, setConfirmOld] = useState<unknown>(null);
  const [confirmNew, setConfirmNew] = useState<unknown>(null);

  // history
  const [historyKey, setHistoryKey] = useState<string | null>(null);
  const [history, setHistory] = useState<HistoryRow[]>([]);

  const load = useCallback(async () => {
    const sb = getSupabase();
    if (!sb) return;
    setLoading(true);
    const { data, error: err } = await sb
      .from('app_settings')
      .select('key, value, value_type, category, label_ar, description_ar, min_value, max_value, is_public, updated_at, updated_by')
      .order('category', { ascending: true })
      .order('key', { ascending: true });
    if (err) setError('تعذّر تحميل الإعدادات. حاول مرة أخرى.');
    else {
      setRows((data ?? []) as SettingRow[]);
      setError(null);
    }
    setLoading(false);
  }, []);

  useEffect(() => { void load(); }, [load]);

  useEffect(() => {
    const s = searchParams.get('section');
    if (s) setActiveSection(s);
  }, [searchParams]);

  const setSection = (s: string) => {
    setActiveSection(s);
    const params = new URLSearchParams(searchParams.toString());
    params.set('section', s);
    router.replace(`/settings/app?${params.toString()}`);
  };

  const rowByKey = useMemo(() => {
    const m = new Map<string, SettingRow>();
    rows.forEach((r) => m.set(r.key, r));
    return m;
  }, [rows]);

  /**
   * The rows, gathered into the tabs he asked for.
   *
   * A tab is a fixed list of keys, not a database category: `dispatch` in the
   * table mixes shipping with trips, and `general` mixes the theme with vehicles
   * and zones. `verify-settings-tabs` fails if a key lands in two tabs or in
   * none, so nothing can disappear between them.
   */
  const grouped = useMemo(() => {
    const byKey = new Map(rows.map((row) => [row.key, row]));
    const g: Record<string, SettingRow[]> = {};
    for (const tab of SETTINGS_TABS) {
      g[tab.id] = tab.keys.map((key) => byKey.get(key)).filter((row): row is SettingRow => Boolean(row));
    }
    return g;
  }, [rows]);

  /**
   * Words that name a unit also find the settings measured in that unit.
   *
   * Someone looking for the kitchen dispatch wait types «وقت» or «دقيقة», not
   * the setting's name. Without this, a setting whose label never says
   * «دقيقة» answers «مفيش إعداد» even though it is a number of minutes.
   */
  const UNIT_SUFFIXES: Record<string, string[]> = {
    وقت: ['_minutes', '_seconds', '_days', '_hours'],
    دقيقة: ['_minutes'],
    دقيقه: ['_minutes'],
    دقايق: ['_minutes'],
    دقائق: ['_minutes'],
    ثانية: ['_seconds'],
    ثواني: ['_seconds'],
    يوم: ['_days'],
    أيام: ['_days'],
    ايام: ['_days'],
    ساعة: ['_hours'],
    ساعات: ['_hours'],
  };

  const filteredRows = useMemo(() => {
    const q = search.trim().toLowerCase();
    if (!q) return null;
    const suffixes = UNIT_SUFFIXES[q] ?? [];
    return rows.filter((r) => {
      const name = (r.label_ar ?? r.key).toLowerCase();
      const meaning = (r.description_ar ?? '').toLowerCase();
      const key = r.key.toLowerCase();
      return (
        name.includes(q) ||
        key.includes(q) ||
        meaning.includes(q) ||
        suffixes.some((suffix) => key.endsWith(suffix))
      );
    });
  }, [rows, search]);

  const searching = search.trim().length > 0;

  /**
   * A search looks through every setting, not only the open section.
   *
   * It used to filter the open section alone, so a key that lived in another
   * section answered «مفيش إعدادات» — which is how «مهلة إرسال طلب المطبخ» stayed
   * unfindable even after it had a name.
   */
  const displayRows = useMemo(() => {
    if (searching) return filteredRows ?? [];
    return grouped[activeSection] ?? grouped[SETTINGS_TABS[0].id] ?? [];
  }, [grouped, activeSection, filteredRows, searching]);

  const isModified = (row: SettingRow): boolean => {
    const d = DEFAULTS[row.key];
    if (d === undefined) return false;
    if (typeof d === 'number') return Number(row.value) !== d;
    if (typeof d === 'boolean') return Boolean(row.value) !== d;
    return JSON.stringify(d) !== JSON.stringify(row.value);
  };

  const validate = (row: SettingRow, val: string): string | null => {
    const vt = row.value_type;
    if (vt === 'number' || vt === 'percentage' || vt === 'money' || vt === 'duration_seconds') {
      const n = Number(val);
      if (!Number.isFinite(n)) return 'يجب إدخال رقم صالح.';
      if (row.min_value != null && n < row.min_value) return `القيمة يجب أن تكون ${row.min_value} أو أكثر.`;
      if (row.max_value != null && n > row.max_value) return `القيمة يجب أن تكون ${row.max_value} أو أقل.`;
      return null;
    }
    if (vt === 'json') {
      try { JSON.parse(val); } catch { return 'JSON غير صالح.'; }
      return null;
    }
    return null;
  };

  /**
   * A description that says the title again is noise on a phone.
   *
   * «عدد الرحلات قبل التأمين» then «عدد الرحلات قبل تفعيل التأمين» is one fact
   * written twice; the row keeps the second only when it adds something.
   */
  const showsDescription = (row: SettingRow): boolean => {
    const description = (row.description_ar ?? '').trim();
    if (!description) return false;
    const label = (row.label_ar ?? row.key).replace(/[()٠-٩0-9\s]/g, '');
    const restated = description.replace(/[()٠-٩0-9\s]/g, '');
    return !(restated.startsWith(label) || label.startsWith(restated)) || restated.length > label.length * 1.6;
  };

  /** One field of a json group, written back into the object it belongs to. */
  const setJsonField = (key: string, draft: string, name: string, value: string | number | boolean) => {
    const parsed = safeParse(draft);
    if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) return;
    setDraft(key, JSON.stringify({ ...(parsed as Record<string, unknown>), [name]: value }, null, 0));
  };

  const getDraft = (row: SettingRow): string => {
    if (drafts[row.key] !== undefined) return drafts[row.key];
    if (row.value_type === 'boolean') return row.value ? 'true' : 'false';
    if (typeof row.value === 'string') return row.value.replace(/^"|"$/g, '');
    if (row.value_type === 'json') return JSON.stringify(row.value);
    return String(row.value ?? '');
  };

  const setDraft = (key: string, v: string) => {
    setDrafts((p) => ({ ...p, [key]: v }));
    const row = rowByKey.get(key);
    if (row) {
      const e = validate(row, v);
      setErrors((p) => {
        const n = { ...p };
        if (e) n[key] = e; else delete n[key];
        return n;
      });
    }
  };

  const changedKeys = useMemo(() => {
    return rows.filter((row) => {
      const d = getDraft(row);
      const original = row.value_type === 'boolean'
        ? (row.value ? 'true' : 'false')
        : row.value_type === 'json'
        ? JSON.stringify(row.value)
        : typeof row.value === 'string' ? row.value.replace(/^"|"$/g, '') : String(row.value ?? '');
      return d !== original;
    }).map((r) => r.key);
  }, [rows, drafts]);

  const hasErrors = changedKeys.some((k) => errors[k]);

  const requestSave = (row: SettingRow) => {
    const val = getDraft(row);
    const e = validate(row, val);
    if (e) {
      setErrors((p) => ({ ...p, [row.key]: e }));
      return;
    }
    const parsed = parseValue(row, val);
    if (parsed === undefined) return;
    const original = row.value;
    setConfirmKey(row.key);
    setConfirmOld(original);
    setConfirmNew(parsed);
  };

  /** The typed value a draft string means, or undefined when it is not valid JSON. */
  const parseValue = (row: SettingRow, val: string): unknown => {
    const vt = row.value_type;
    if (vt === 'number' || vt === 'percentage' || vt === 'money' || vt === 'duration_seconds') {
      return Number(val);
    }
    if (vt === 'boolean') return val === 'true';
    if (vt === 'string') return val;
    try {
      return JSON.parse(val);
    } catch {
      return undefined;
    }
  };

  /** «إعداد واحد» / «إعدادين» / «٥ إعدادات» — a count that reads as Arabic, not as a counter. */
  const countAr = (n: number): string => {
    if (n === 1) return 'إعداد واحد';
    if (n === 2) return 'إعدادين';
    return `${n} إعدادات`;
  };

  const doSave = async () => {
    if (!confirmKey) return;
    const row = rowByKey.get(confirmKey);
    if (!row) return;
    const sb = getSupabase();
    if (!sb) return;
    setBusy(true);
    const { error: err } = await sb.rpc('admin_update_setting', { p_key: confirmKey, p_value: confirmNew });
    setBusy(false);
    setConfirmKey(null);
    if (err) {
      setMessage('تعذّر الحفظ. حاول مرة أخرى.');
      return;
    }
    setMessage(`تم حفظ «${row.label_ar ?? row.key}»`);
    setDrafts((p) => { const n = { ...p }; delete n[confirmKey]; return n; });
    void load();
  };

  /**
   * Saves every changed row, not only the first.
   *
   * The button said «حفظ ٣ تغييرات» and wrote one of them: the other two stayed
   * dirty, the badge stayed up, and the screen said nothing had happened. One
   * button, one confirm, one result that names how many rows were written.
   */
  const saveAll = async () => {
    if (changedKeys.length === 0 || busy) return;
    const invalid = changedKeys.filter((key) => {
      const row = rowByKey.get(key);
      return row ? validate(row, drafts[key] ?? '') !== null : true;
    });
    if (invalid.length > 0) {
      setMessage(`فيه ${invalid.length} قيمة مش صالحة — صلّحها الأول.`);
      return;
    }
    const sb = getSupabase();
    if (!sb) return;
    setBusy(true);
    const written: string[] = [];
    const failed: string[] = [];
    for (const key of changedKeys) {
      const row = rowByKey.get(key);
      if (!row) continue;
      const parsed = parseValue(row, drafts[key] ?? '');
      const { error } = await sb.rpc('admin_update_setting', { p_key: key, p_value: parsed });
      if (error) failed.push(row.label_ar ?? key);
      else written.push(key);
    }
    setBusy(false);
    if (written.length > 0) {
      setDrafts((prev) => {
        const next = { ...prev };
        for (const key of written) delete next[key];
        return next;
      });
    }
    if (failed.length > 0) {
      setMessage(`اتحفظ ${countAr(written.length)}، وفشل ${failed.length}: ${failed.join('، ')} — القيمة القديمة لسه شغّالة.`);
    } else {
      setMessage(`اتحفظ ${countAr(written.length)}. ده بيسري على كل طلب جديد من دلوقتي.`);
    }
    void load();
  };

  const revertToDefault = async (key: string) => {
    const row = rowByKey.get(key);
    if (!row) return;
    const def = DEFAULTS[key];
    if (def === undefined) return;
    setDrafts((p) => ({ ...p, [key]: String(def) }));
  };

  const revertHistory = async (key: string, historyId: string) => {
    const sb = getSupabase();
    if (!sb) return;
    if (!window.confirm('الرجوع إلى القيمة القديمة؟')) return;
    setBusy(true);
    const { error: err } = await sb.rpc('revert_setting', { p_key: key, p_history_id: historyId });
    setBusy(false);
    if (err) { setMessage('تعذّر الرجوع. حاول مرة أخرى.'); return; }
    setMessage('تم الرجوع');
    void load();
    if (historyKey === key) void loadHistory(key);
  };

  const loadHistory = async (key: string) => {
    const sb = getSupabase();
    if (!sb) return;
    setHistoryKey(key);
    const { data } = await sb
      .from('app_settings_history')
      .select('id, key, old_value, new_value, changed_by, changed_at, note')
      .eq('key', key)
      .order('changed_at', { ascending: false })
      .limit(20);
    setHistory((data ?? []) as HistoryRow[]);
  };
  if (loading) {
    return (
      <>
        <PageHeader
          title="إعدادات الواجهة"
          subtitle="كل قيمة يقرأها التطبيق: العمولة، التسعير، الإلغاء، المحفظة، التوزيع."
        />
        <Panel>
          <SkeletonTable rows={6} cols={3} />
        </Panel>
      </>
    );
  }

  if (error) {
    return (
      <>
        <PageHeader title="إعدادات الواجهة" subtitle="كل قيمة يقرأها التطبيق من جدول الإعدادات." />
        <Panel>
          <ErrorState message={error} onRetry={() => window.location.reload()} />
        </Panel>
      </>
    );
  }

  // A ?section= left over from the category days names no tab; fall back to the
  // first one rather than render an empty screen.
  const activeTab = SETTINGS_TABS.find((tab) => tab.id === activeSection) ?? SETTINGS_TABS[0];
  const activeLabel = activeTab.label;
  const activeRows = grouped[activeTab.id] ?? [];
  const activePending = activeRows.filter((row) => !wiringOf(row.key).wired).length;

  return (
    <>
      <PageHeader
        title="إعدادات الواجهة"
        subtitle="التعديل هنا يطبّق على كل طلب جديد من دلوقتي. كل تغيير بيتسجّل باسمك في سجل التغييرات."
        actions={
          <>
            <Link href="/settings" className="btn btn-ghost">
              إعدادات التطبيق
            </Link>
            <Link href="/settings/history" className="btn btn-ghost">
              سجل التغييرات
            </Link>
          </>
        }
        meta={
          changedKeys.length > 0 ? (
            <Badge tone="warn">{changedKeys.length} تغييرات مش محفوظة</Badge>
          ) : searching ? (
            <Badge tone="neutral">{displayRows.length} نتيجة في كل الأقسام</Badge>
          ) : (
            <>
              <Badge tone="neutral">
                {activeRows.length} إعداد في «{activeLabel}»
              </Badge>
              {activePending > 0 ? (
                <Badge tone="warn">{activePending} لسه مش موصولين</Badge>
              ) : null}
            </>
          )
        }
      />

      {message ? <Notice tone="ok">{message}</Notice> : null}

      <div className="settings-layout">
        <div className="settings-tabs" role="tablist" aria-label="تبويبات الإعدادات">
          <input
            type="search"
            className="settings-search"
            placeholder="ابحث في كل الإعدادات…"
            value={search}
            onChange={(e) => setSearch(e.target.value)}
            aria-label="بحث في الإعدادات"
          />
          <div className="settings-tab-strip">
            {SETTINGS_TABS.map((tab) => {
              const list = grouped[tab.id] ?? [];
              const pending = list.filter((row) => !wiringOf(row.key).wired).length;
              const active = tab.id === activeSection;
              return (
                <button
                  key={tab.id}
                  type="button"
                  role="tab"
                  aria-selected={active}
                  onClick={() => setSection(tab.id)}
                  className={`settings-tab${active ? ' is-active' : ''}`}
                >
                  <span className="settings-tab-label">{tab.label}</span>
                  <span className="settings-tab-count">
                    {list.length}
                    {pending > 0 ? ` · ${pending} مش موصول` : ''}
                  </span>
                </button>
              );
            })}
          </div>
        </div>

        <div className="settings-main">
          {displayRows.length === 0 ? (
            <Panel>
              <EmptyState
                icon="🔎"
                title={searching ? 'مفيش إعداد بالاسم ده' : 'مفيش إعدادات في القسم ده'}
                message={
                  searching
                    ? 'البحث بيدوّر في كل الإعدادات بالاسم العربي وبمفتاح الإعداد. جرّب كلمة أقصر.'
                    : 'جرّب قسم تاني، أو امسح كلمة البحث فوق.'
                }
              />
            </Panel>
          ) : (
            displayRows.map((row) => {
              const draft = getDraft(row);
              const err = errors[row.key];
              const modified = isModified(row);
              const changed = changedKeys.includes(row.key);
              const vt = row.value_type;
              const unit = unitOf(vt, row.key);
              return (
                <section className="card setting-card" key={row.key} title={row.key}>
                  <div className="setting-row">
                    <div className="setting-label">
                      <div className="setting-title">
                        <strong>{row.label_ar ?? row.key}</strong>
                        {/* The state in a word, on every row: he asked whether a
                            number that nothing reads is waiting for a service or
                            simply forgotten, and a colour cannot answer that. */}
                        {/* One state, one badge. A key with no reader at all is the
                            stronger fact and it replaces the softer one: two badges
                            on a row make the operator pick which to believe. */}
                        {SETTINGS_CATALOGUE[row.key]?.noReader ? (
                          <Badge tone="danger">مفيش حاجة بتقراها</Badge>
                        ) : wiringOf(row.key).wired ? (
                          <Badge tone="neutral">شغال</Badge>
                        ) : (
                          <Badge tone="warn">لسه مش موصول</Badge>
                        )}
                        {modified ? <Badge tone="warn">معدّل</Badge> : null}
                        {modified ? (
                          <button
                            type="button"
                            className="btn btn-quiet btn-sm"
                            onClick={() => void revertToDefault(row.key)}
                          >
                            رجوع للافتراضي
                          </button>
                        ) : null}
                      </div>
                      {/* A not-wired row carries one line: the consequence. A
                          second line saying what the setting is belongs to rows
                          whose number actually does something. */}
                      {wiringOf(row.key).wired && showsDescription(row) ? (
                        <p className="setting-desc">{row.description_ar}</p>
                      ) : null}
                      {SETTINGS_CATALOGUE[row.key]?.noReader ? (
                        <p className="setting-desc">السبب: {SETTINGS_CATALOGUE[row.key].noReader}</p>
                      ) : null}
                      {!wiringOf(row.key).wired ? (
                        <p className="setting-pending">
                          التعديل هنا مش بيتطبق دلوقتي. {wiringOf(row.key).pending}
                        </p>
                      ) : null}
                      {/* The key is not printed: it is English in an Arabic
                          screen, and he has objected to that before. It stays as
                          the row's title for a tooltip, and the search still
                          matches it. */}
                      {searching ? (
                        <span className="setting-range">
                          في «{tabOf(row.key)?.label ?? 'عام'}»
                        </span>
                      ) : null}
                    </div>

                    <div className="setting-control">
                      {vt === 'boolean' ? (
                        <Switch
                          checked={draft === 'true'}
                          onChange={(next) => setDraft(row.key, next ? 'true' : 'false')}
                          label={row.label_ar ?? row.key}
                        />
                      ) : vt === 'json' && flatEntries(safeParse(draft)) ? (
                        <div className="setting-fields">
                          {flatEntries(safeParse(draft))!.map((field) => (
                            <label key={field.name} className="setting-field">
                              <span className="setting-field-name">{fieldLabel(field.name)}</span>
                              {typeof field.value === 'boolean' ? (
                                <Switch
                                  checked={field.value}
                                  onChange={(next) =>
                                    setJsonField(row.key, draft, field.name, next)
                                  }
                                  label={fieldLabel(field.name)}
                                />
                              ) : (
                                <input
                                  type={isColour(field.value) ? 'color' : 'text'}
                                  inputMode={typeof field.value === 'number' ? 'decimal' : undefined}
                                  value={String(field.value)}
                                  dir={isColour(field.value) ? 'ltr' : undefined}
                                  onChange={(e) =>
                                    setJsonField(
                                      row.key,
                                      draft,
                                      field.name,
                                      typeof field.value === 'number'
                                        ? Number(e.target.value)
                                        : e.target.value,
                                    )
                                  }
                                />
                              )}
                            </label>
                          ))}
                        </div>
                      ) : vt === 'json' ? (
                        <textarea
                          value={draft}
                          onChange={(e) => setDraft(row.key, e.target.value)}
                          dir="ltr"
                          style={{ minHeight: 72, fontFamily: 'monospace' }}
                        />
                      ) : (
                        <div className="setting-number">
                          <input
                            type="text"
                            inputMode="decimal"
                            value={draft}
                            onChange={(e) => setDraft(row.key, e.target.value)}
                            dir="ltr"
                            style={err ? { borderColor: 'var(--danger)' } : undefined}
                          />
                          {unit ? <span>{unit}</span> : null}
                        </div>
                      )}
                      {err ? <span className="setting-error">{err}</span> : null}
                      {!err && (row.min_value != null || row.max_value != null) ? (
                        <span className="setting-range">
                          من {row.min_value ?? '—'} إلى {row.max_value ?? '—'}
                        </span>
                      ) : null}
                    </div>
                  </div>

                  <div className="setting-actions">
                    <button
                      type="button"
                      className="btn btn-ghost btn-sm"
                      onClick={() => requestSave(row)}
                      disabled={!changed || !!err || busy}
                    >
                      حفظ
                    </button>
                    <button
                      type="button"
                      className="btn btn-quiet btn-sm"
                      onClick={() => void loadHistory(row.key)}
                    >
                      سجل التغييرات
                    </button>
                  </div>

                  {historyKey === row.key ? (
                    <div className="setting-history">
                      {history.length === 0 ? (
                        <p className="setting-range">لا توجد تغييرات على هذا الإعداد.</p>
                      ) : (
                        <div className="table-wrap">
                          <table>
                            <thead>
                              <tr>
                                <th>الوقت</th>
                                <th>قديم</th>
                                <th>جديد</th>
                                <th>إجراء</th>
                              </tr>
                            </thead>
                            <tbody>
                              {history.map((h) => (
                                <tr key={h.id}>
                                  <td data-label="الوقت">{dateTime(h.changed_at)}</td>
                                  <td data-label="قديم">
                                    <code>{fmt(h.old_value, row.value_type)}</code>
                                  </td>
                                  <td data-label="جديد">
                                    <code>{fmt(h.new_value, row.value_type)}</code>
                                  </td>
                                  <td data-label="إجراء">
                                    {h.old_value != null ? (
                                      <button
                                        type="button"
                                        className="btn btn-ghost btn-sm"
                                        onClick={() => void revertHistory(row.key, h.id)}
                                        disabled={busy}
                                      >
                                        رجوع
                                      </button>
                                    ) : (
                                      <span style={{ color: 'var(--muted)' }}>—</span>
                                    )}
                                  </td>
                                </tr>
                              ))}
                            </tbody>
                          </table>
                        </div>
                      )}
                    </div>
                  ) : null}
                </section>
              );
            })
          )}
        </div>

        {/* The save button sits under the rows it saves, not above the tabs: a
            control that commits changes should not appear before them. */}
        <div className="settings-savebar">
          <span className="settings-savebar-count">
            {changedKeys.length > 0
              ? `${changedKeys.length} تغيير مش محفوظ`
              : 'مفيش تغييرات مش محفوظة'}
          </span>
          <button
            type="button"
            onClick={() => void saveAll()}
            disabled={changedKeys.length === 0 || hasErrors || busy}
          >
            {busy
              ? 'جارٍ الحفظ…'
              : changedKeys.length > 0
                ? `حفظ ${changedKeys.length} تغييرات`
                : 'حفظ التعديلات'}
          </button>
        </div>
      </div>

      <Modal
        open={!!confirmKey}
        title="تأكيد التغيير"
        onClose={() => setConfirmKey(null)}
        width="max-w-md"
        footer={
          <>
            <button type="button" className="btn btn-ghost" onClick={() => setConfirmKey(null)}>
              إلغاء
            </button>
            <button type="button" onClick={() => void doSave()} disabled={busy}>
              {busy ? 'جارٍ الحفظ…' : 'تأكيد'}
            </button>
          </>
        }
      >
        <p style={{ margin: 0, fontSize: 'var(--fs-sm)', lineHeight: 1.7 }}>
          ستغيّر «{rowByKey.get(confirmKey ?? '')?.label_ar ?? confirmKey}» من{' '}
          {fmt(confirmOld, rowByKey.get(confirmKey ?? '')?.value_type ?? '')} إلى{' '}
          {fmt(confirmNew, rowByKey.get(confirmKey ?? '')?.value_type ?? '')}. ده هيأثر على كل طلب جديد
          من دلوقتي.
        </p>
      </Modal>
    </>
  );
}
