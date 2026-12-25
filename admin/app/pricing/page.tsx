'use client';

import Link from 'next/link';
import { useMemo, useState } from 'react';
import {
  Badge,
  ErrorState,
  Field,
  Metric,
  NotWired,
  PageHeader,
  Panel,
  Skeleton,
  Toggle,
  btnCls,
  cx,
  ghostCls,
  inputCls,
  tableCls,
  tdCls,
  thCls,
} from '@/components/kit';
import { ConfirmButton } from '@/components/confirm';
import { useToast } from '@/components/toast';
import { money } from '@/lib/format';
import { NOT_WRITTEN, wrote } from '@/lib/write';
import { readSetting, requireClient, writeSetting } from '@/lib/settings';
import { useAsync } from '@/lib/use-async';

type ServiceType = {
  id: string;
  code: string;
  name: string;
  scope: string;
  base_fare: number;
  per_km: number;
  per_min: number;
  min_fare: number;
  hourly_rate: number;
  active: boolean;
  service_id?: string | null;
};

type ServiceCard = { id: string; code: string; name_ar: string };

/** Fare rows are not services: show the parent service name next to each one. */
const TYPE_PARENT: Record<string, string> = {
  inside_city: 'ride',
  delivery: 'delivery_agent',
  delivery_agent: 'delivery_agent',
  intercity: 'ride',
  sedan: 'ride',
  premium: 'ride',
  scooter: 'ride',
  ride: 'ride',
  freight: 'ship',
  parcel: 'ship',
  market: 'grocery',
  grocery: 'grocery',
  school: 'school',
};

const CARD_PARENT: Record<string, string> = { delivery: 'delivery_agent' };

/** The service workspace that owns a fare row, for the quick link. */
const serviceCodeFor = (row: ServiceType, cards: ServiceCard[]): string => {
  const mapped = TYPE_PARENT[row.code];
  if (mapped) return CARD_PARENT[mapped] ?? mapped;
  if (row.service_id) {
    const byId = cards.find((item) => item.id === row.service_id);
    if (byId) return CARD_PARENT[byId.code] ?? byId.code;
  }
  return CARD_PARENT[row.code] ?? row.code;
};

const parentServiceName = (row: ServiceType, cards: ServiceCard[]): string | null => {
  if (cards.length === 0) return null;
  let card: ServiceCard | null = null;
  const mapped = TYPE_PARENT[row.code];
  if (mapped) card = cards.find((item) => item.code === mapped) ?? null;
  if (!card && row.service_id) card = cards.find((item) => item.id === row.service_id) ?? null;
  if (!card) card = cards.find((item) => item.code === row.code) ?? null;
  if (!card) return null;
  const target = CARD_PARENT[card.code];
  const canonical = target ? cards.find((item) => item.code === target) : null;
  return (canonical ?? card).name_ar;
};

type Level = {
  id: string;
  name: string;
  min_trips: number;
  max_complaints: number;
  commission_discount: number;
  sort: number;
};

type SurgeWindow = { start: string; end: string; multiplier: number };

type PricingRules = {
  tier_multipliers: { intra: number; inter: number; travel: number };
  surge_enabled: boolean;
  surge_multiplier: number;
  surge_windows: SurgeWindow[];
  tax_pct: number;
  cancellation_fee: number;
  waiting_fee: number;
};

/**
 * The base commission lives in `app_settings.commission_rides` — one row, read by
 * `company_commission_rate()` in the database and by the captain screens in the
 * app. This page used to keep a second copy in `pricing_rules.commission_base_rate`
 * that nothing charged.
 */
const DEFAULT_COMMISSION_RATE = 10;

/**
 * The shipping add-on fees (`app_settings.shipment_addons`). The app reads this
 * row through `ShipmentAddOns`; the amounts it ships with are only a fallback,
 * so these five numbers have exactly one editable home — this form.
 */
type ShipmentAddOnFees = { fixed_fee: number; percent_fee: number };

const SHIPPING_ADDON_LABELS: { key: string; label: string }[] = [
  { key: 'insurance', label: 'تأمين شامل' },
  { key: 'express', label: 'توصيل سريع' },
  { key: 'proof', label: 'إثبات تسليم' },
  { key: 'cooling', label: 'تبريد' },
  { key: 'cod', label: 'الدفع عند الاستلام (نسبة)' },
];

/**
 * The platform service fee, per service (`app_settings.service_fees`). One entry
 * per service code, so a service's costs can be priced on their own instead of
 * one number shared by every service. The app reads it through `ServiceFees`.
 */
const DEFAULT_SERVICE_FEES: Record<string, number> = {
  ride: 3,
  delivery_agent: 0,
  ship: 5,
  grocery: 0,
  school: 0,
};

const DEFAULT_SHIPMENT_ADDONS: Record<string, ShipmentAddOnFees> = {
  insurance: { fixed_fee: 15, percent_fee: 0 },
  express: { fixed_fee: 25, percent_fee: 0 },
  proof: { fixed_fee: 5, percent_fee: 0 },
  cooling: { fixed_fee: 40, percent_fee: 0 },
  cod: { fixed_fee: 0, percent_fee: 0.01 },
};

const DEFAULT_RULES: PricingRules = {
  tier_multipliers: { intra: 1, inter: 1.4, travel: 2.8 },
  surge_enabled: false,
  surge_multiplier: 1.25,
  surge_windows: [
    { start: '07:00', end: '10:00', multiplier: 1.25 },
    { start: '16:00', end: '20:00', multiplier: 1.25 },
  ],
  tax_pct: 0,
  cancellation_fee: 0,
  waiting_fee: 0,
};

type SchoolPricing = {
  monthly_price: string;
  quarterly_price: string;
  annual_price: string;
  sibling_discount_second: string;
  sibling_discount_third: string;
  registration_fee: string;
};

const DEFAULT_SCHOOL: SchoolPricing = {
  monthly_price: '900',
  quarterly_price: '2500',
  annual_price: '9000',
  sibling_discount_second: '10',
  sibling_discount_third: '15',
  registration_fee: '150',
};

type FareDraft = Record<string, { base_fare: string; per_km: string; per_min: string; min_fare: string; hourly_rate: string }>;

const draftFromRows = (rows: ServiceType[]): FareDraft =>
  Object.fromEntries(
    rows.map((row) => [
      row.id,
      {
        base_fare: String(row.base_fare ?? 0),
        per_km: String(row.per_km ?? 0),
        per_min: String(row.per_min ?? 0),
        min_fare: String(row.min_fare ?? 0),
        hourly_rate: String(row.hourly_rate ?? 0),
      },
    ]),
  );

const toNumber = (value: string): number | null => {
  const n = Number(value);
  return Number.isFinite(n) && n >= 0 ? n : null;
};

const loadPricing = async () => {
  const sb = requireClient();
  const [types, levels, cards] = await Promise.all([
    sb
      .from('service_types')
      .select('id, code, name, scope, base_fare, per_km, per_min, min_fare, hourly_rate, active, service_id')
      .order('sort_order', { ascending: true }),
    sb
      .from('levels')
      .select('id, name, min_trips, max_complaints, commission_discount, sort')
      .order('sort', { ascending: true }),
    sb.from('services').select('id, code, name_ar').order('sort_order', { ascending: true }),
  ]);
  if (types.error) throw new Error(`تعذّر تحميل الأسعار: ${types.error.message}`);
  if (levels.error) throw new Error(`تعذّر تحميل المستويات: ${levels.error.message}`);
  const rules = await readSetting<PricingRules>('pricing_rules', DEFAULT_RULES);
  const addons = await readSetting<Record<string, ShipmentAddOnFees>>(
    'shipment_addons',
    DEFAULT_SHIPMENT_ADDONS,
  );
  const serviceFees = await readSetting<Record<string, number>>(
    'service_fees',
    DEFAULT_SERVICE_FEES,
  );
  const commissionRow = await readSetting<number | string>('commission_rides', DEFAULT_COMMISSION_RATE);
  const commission = Number(commissionRow);
  return {
    types: (types.data ?? []) as ServiceType[],
    levels: (levels.data ?? []) as Level[],
    cards: (cards.data ?? []) as ServiceCard[],
    rules: { ...DEFAULT_RULES, ...rules, tier_multipliers: { ...DEFAULT_RULES.tier_multipliers, ...(rules.tier_multipliers ?? {}) } },
    addons: { ...DEFAULT_SHIPMENT_ADDONS, ...addons },
    serviceFees: { ...DEFAULT_SERVICE_FEES, ...serviceFees },
    companyRate: Number.isFinite(commission) ? commission : DEFAULT_COMMISSION_RATE,
  };
};

export default function PricingPage() {
  const toast = useToast();
  const { data, loading, error, reload } = useAsync(loadPricing, []);
  const [fares, setFares] = useState<FareDraft | null>(null);
  const [rules, setRules] = useState<PricingRules | null>(null);
  const [levels, setLevels] = useState<Level[] | null>(null);
  const [school, setSchool] = useState<SchoolPricing>(DEFAULT_SCHOOL);
  const [commissionRate, setCommissionRate] = useState<number | null>(null);
  const [addons, setAddons] = useState<Record<string, ShipmentAddOnFees> | null>(null);
  const [serviceFees, setServiceFees] = useState<Record<string, number> | null>(null);
  const [previewKm, setPreviewKm] = useState('10');
  const [previewTier, setPreviewTier] = useState<'intra' | 'inter' | 'travel'>('intra');
  const [busy, setBusy] = useState<string | null>(null);

  const types = useMemo(() => data?.types ?? [], [data]);
  const cards = useMemo(() => data?.cards ?? [], [data]);
  const fareDraft = useMemo(() => fares ?? draftFromRows(types), [fares, types]);
  const ruleDraft = rules ?? (data?.rules ?? DEFAULT_RULES);
  const commissionDraft = commissionRate ?? data?.companyRate ?? DEFAULT_COMMISSION_RATE;
  const addonDraft = addons ?? data?.addons ?? DEFAULT_SHIPMENT_ADDONS;
  const serviceFeeDraft = serviceFees ?? data?.serviceFees ?? DEFAULT_SERVICE_FEES;

  /// One row per service, named from the `services` catalogue the app shows.
  const serviceFeeRows = useMemo(() => {
    const fromCatalogue = cards.map((card) => ({ code: card.code, name: card.name_ar }));
    const known = new Set(fromCatalogue.map((row) => row.code));
    for (const code of Object.keys(serviceFeeDraft)) {
      if (known.has(code)) continue;
      fromCatalogue.push({ code, name: code });
    }
    return fromCatalogue;
  }, [cards, serviceFeeDraft]);

  const patchAddon = (key: string, patch: Partial<ShipmentAddOnFees>) =>
    setAddons({ ...addonDraft, [key]: { ...addonDraft[key], ...patch } });
  const levelDraft = levels ?? (data?.levels ?? []);

  const km = Math.max(1, Number(previewKm) || 10);
  const multiplier = ruleDraft.tier_multipliers[previewTier] || 1;
  const surgeFactor = ruleDraft.surge_enabled ? ruleDraft.surge_multiplier || 1 : 1;

  const previews = useMemo(
    () =>
      types.map((row) => {
        const draft = fareDraft[row.id];
        const base = Number(draft?.base_fare ?? row.base_fare ?? 0);
        const perKm = Number(draft?.per_km ?? row.per_km ?? 0);
        const perMin = Number(draft?.per_min ?? row.per_min ?? 0);
        const minFare = Number(draft?.min_fare ?? row.min_fare ?? 0);
        const raw = (base + perKm * km + perMin * km * 2.5) * multiplier * surgeFactor;
        return { code: row.code, name: row.name, price: Math.max(minFare, raw), minFare };
      }),
    [types, fareDraft, km, multiplier, surgeFactor],
  );

  const saveFares = async () => {
    const sb = requireClient();
    const updates: { id: string; payload: Record<string, number> }[] = [];
    for (const row of types) {
      const draft = fareDraft[row.id];
      const parsed = {
        base_fare: toNumber(draft.base_fare),
        per_km: toNumber(draft.per_km),
        per_min: toNumber(draft.per_min),
        min_fare: toNumber(draft.min_fare),
        hourly_rate: toNumber(draft.hourly_rate),
      };
      if (Object.values(parsed).some((value) => value === null)) {
        toast.error(`قيمة غير صحيحة في «${row.name}» — كل الأسعار أرقام موجبة.`);
        return;
      }
      updates.push({ id: row.id, payload: parsed as Record<string, number> });
    }
    setBusy('fares');
    try {
      for (const update of updates) {
        const { data: written, error: updateError } = await sb
          .from('service_types')
          .update({ ...update.payload, updated_at: new Date().toISOString() })
          .eq('id', update.id)
          .select('id');
        if (updateError) throw new Error(updateError.message);
        if (!wrote(written)) throw new Error(`السعر ${update.id.slice(0, 8)}: ${NOT_WRITTEN}`);
      }
      toast.success(`تم حفظ أسعار ${updates.length} خدمة`);
      reload();
      setFares(null);
    } catch (err) {
      toast.error(err instanceof Error ? err.message : 'تعذّر حفظ الأسعار');
    } finally {
      setBusy(null);
    }
  };

  const saveRules = async () => {
    const t = ruleDraft.tier_multipliers;
    if (t.intra < 0.5 || t.inter < 0.5 || t.travel < 0.5 || t.intra > 5 || t.inter > 5 || t.travel > 5) {
      toast.error('مضاعفات الفئة يجب أن تكون بين ٠.٥ و٥.');
      return;
    }
    if (ruleDraft.surge_multiplier < 1 || ruleDraft.surge_multiplier > 3) {
      toast.error('مضاعف الذروة بين ١.٠ و٣.٠.');
      return;
    }
    if (ruleDraft.tax_pct < 0 || ruleDraft.tax_pct > 20) {
      toast.error('نسبة الضريبة بين ٠ و٢٠٪.');
      return;
    }
    if (commissionDraft < 0 || commissionDraft > 30) {
      toast.error('المعدّل الأساسي للعمولة بين ٠ و٣٠٪.');
      return;
    }
    setBusy('rules');
    try {
      // The commission is its own row, written through the validated admin RPC so
      // it lands in `app_settings_history` like every other setting.
      const sb = requireClient();
      const { error: commissionError } = await sb.rpc('admin_update_setting', {
        p_key: 'commission_rides',
        p_value: commissionDraft,
      });
      if (commissionError) throw new Error(commissionError.message);
      await writeSetting('pricing_rules', ruleDraft);
      await writeSetting('shipment_addons', addonDraft);
      await writeSetting('service_fees', serviceFeeDraft);
      toast.success('تم حفظ قواعد التسعير والعمولة ورسوم الخدمات وإضافات الشحن');
    } catch (err) {
      toast.error(err instanceof Error ? err.message : 'تعذّر الحفظ');
    } finally {
      setBusy(null);
    }
  };

  const saveLevels = async () => {
    const sb = requireClient();
    const invalid = levelDraft.find(
      (level) => Number(level.commission_discount) < 0 || Number(level.commission_discount) > 30,
    );
    if (invalid) {
      toast.error(`خصم العمولة في «${invalid.name}» يجب أن يكون بين ٠ و٣٠ نقطة.`);
      return;
    }
    setBusy('levels');
    try {
      for (const level of levelDraft) {
        const { data: written, error: updateError } = await sb
          .from('levels')
          .update({
            name: level.name,
            min_trips: Number(level.min_trips),
            max_complaints: Number(level.max_complaints),
            commission_discount: Number(level.commission_discount),
            updated_at: new Date().toISOString(),
          })
          .eq('id', level.id)
          .select('id');
        if (updateError) throw new Error(updateError.message);
        if (!wrote(written)) throw new Error(`المستوى ${level.name}: ${NOT_WRITTEN}`);
      }
      toast.success('تم حفظ مستويات الكباتن');
      reload();
      setLevels(null);
    } catch (err) {
      toast.error(err instanceof Error ? err.message : 'تعذّر حفظ المستويات');
    } finally {
      setBusy(null);
    }
  };

  const applySchoolPricing = async () => {
    const sb = requireClient();
    const payload = {
      monthly_price: toNumber(school.monthly_price),
      quarterly_price: toNumber(school.quarterly_price),
      annual_price: toNumber(school.annual_price),
      sibling_discount_second: toNumber(school.sibling_discount_second),
      sibling_discount_third: toNumber(school.sibling_discount_third),
      registration_fee: toNumber(school.registration_fee),
    };
    if (Object.values(payload).some((value) => value === null)) {
      toast.error('كل قيم أسعار المدارس يجب أن تكون أرقامًا موجبة.');
      return;
    }
    setBusy('school');
    try {
      const { data: written, error: updateError } = await sb
        .from('schools')
        .update(payload as Record<string, number>)
        .not('id', 'is', null)
        .select('id');
      if (updateError) throw new Error(updateError.message);
      if (!wrote(written)) throw new Error(NOT_WRITTEN);
      toast.success('تم تطبيق أسعار المدارس على كل المدارس المسجّلة');
    } catch (err) {
      toast.error(err instanceof Error ? err.message : 'تعذّر تطبيق الأسعار');
    } finally {
      setBusy(null);
    }
  };

  if (loading) {
    return (
      <>
        <PageHeader title="التسعير والعمولة" />
        <div className="grid gap-3">
          <Skeleton className="h-24" />
          <Skeleton className="h-56" />
          <Skeleton className="h-40" />
        </div>
      </>
    );
  }

  if (error) {
    return (
      <>
        <PageHeader title="التسعير والعمولة" />
        <ErrorState message={error} onRetry={reload} />
      </>
    );
  }

  return (
    <>
      <PageHeader
        title="التسعير والعمولة"
        subtitle="أسعار الخدمات ومستويات العمولة تُحفظ في جداول يقرأها التطبيق فعلًا. قواعد الذروة والضريبة محفوظة كإعداد مستقبلي."
        actions={
          <button type="button" className={ghostCls} onClick={reload}>
            تحديث
          </button>
        }
      />

      <div className="mb-4 rounded-md border border-line bg-surface2/50 px-3 py-2 text-xs text-muted">
        لتعديل مركبات خدمة واحدة وأسعارها في مكان واحد، افتح <strong className="text-ink">الخدمات ← الخدمة ← المركبات والتسعير</strong>.
        هذا الجدول يبقى للمقارنة بين كل الخدمات دفعة واحدة.
      </div>

      <div className="mb-4 grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
        <Metric
          label="عمولة المنصة الحالية"
          value={`${commissionDraft}٪`}
          hint="صف commission_rides — تقرأه company_commission_rate()"
        />
        <Metric label="خدمات مسعّرة" value={types.length} hint="صف في جدول أنواع الخدمات" />
        <Metric label="مستويات الكباتن" value={levelDraft.length} />
        <Metric label="مضاعف الفئة المعروض" value={multiplier} hint={previewTier === 'intra' ? 'داخلي' : previewTier === 'inter' ? 'خارجي' : 'سفر'} />
      </div>

      <div className="flex flex-col gap-4">
        <Panel
          title="أ) تسعيرة الرحلات — لكل خدمة"
          description="السعر الأساسي + سعر الكيلومتر × المسافة + سعر الدقيقة × الدقائق. أقل سعر هو اللي يحكم الناتج النهائي."
          actions={
            <button type="button" className={btnCls} onClick={() => void saveFares()} disabled={busy === 'fares'}>
              {busy === 'fares' ? 'جارٍ الحفظ…' : 'حفظ الأسعار'}
            </button>
          }
        >
          <div className="mb-3 flex flex-wrap items-end gap-3">
            <Field label="مسافة المعاينة (كم)" className="w-32">
              <input
                className={inputCls}
                dir="ltr"
                inputMode="numeric"
                value={previewKm}
                onChange={(event) => setPreviewKm(event.target.value)}
              />
            </Field>
            <Field label="الفئة" className="w-40">
              <select
                className={inputCls}
                value={previewTier}
                onChange={(event) => setPreviewTier(event.target.value as 'intra' | 'inter' | 'travel')}
              >
                <option value="intra">داخلي ×{ruleDraft.tier_multipliers.intra}</option>
                <option value="inter">خارجي ×{ruleDraft.tier_multipliers.inter}</option>
                <option value="travel">سفر ×{ruleDraft.tier_multipliers.travel}</option>
              </select>
            </Field>
            <div className="rounded-md border border-brand/40 bg-brand/10 px-3 py-2 text-sm">
              <span className="text-muted">تسعيرة {km} كم: </span>
              <span className="font-bold text-ink">{money(previews.find((p) => p.code === 'inside_city')?.price ?? 0)}</span>
              <span className="text-2xs text-muted"> (داخل المدينة)</span>
            </div>
          </div>

          <div className="overflow-x-auto">
            <table className={tableCls}>
              <thead>
                <tr className="border-b border-line">
                  <th className={thCls}>الخدمة</th>
                  <th className={thCls}>أساسي</th>
                  <th className={thCls}>للكيلومتر</th>
                  <th className={thCls}>للدقيقة</th>
                  <th className={thCls}>أقل سعر</th>
                  <th className={thCls}>بالساعة</th>
                  <th className={thCls}>معاينة {km} كم</th>
                  <th className={thCls}>إدارة</th>
                </tr>
              </thead>
              <tbody>
                {types.map((row) => (
                  <tr key={row.id} className="border-b border-line/60">
                    <td className={cx(tdCls, 'whitespace-nowrap font-semibold')}>
                      {row.name}
                      {!row.active ? <Badge tone="warn">مخفية</Badge> : null}
                      <div className="text-2xs font-normal text-muted">
                        الكود: <span className="font-mono" dir="ltr">{row.code}</span>
                      </div>
                      {parentServiceName(row, cards) ? (
                        <div className="text-2xs font-normal text-muted">
                          فئة تسعير تابعة لخدمة: {parentServiceName(row, cards)}
                        </div>
                      ) : null}
                    </td>
                    {(['base_fare', 'per_km', 'per_min', 'min_fare', 'hourly_rate'] as const).map((key) => (
                      <td key={key} className={tdCls}>
                        <input
                          className={cx(inputCls, 'w-24')}
                          dir="ltr"
                          inputMode="decimal"
                          aria-label={`${row.name} — ${key}`}
                          value={fareDraft[row.id]?.[key] ?? ''}
                          onChange={(event) =>
                            setFares({
                              ...fareDraft,
                              [row.id]: { ...fareDraft[row.id], [key]: event.target.value },
                            })
                          }
                        />
                      </td>
                    ))}
                    <td className={cx(tdCls, 'whitespace-nowrap font-semibold text-brand')}>
                      {money(previews.find((p) => p.code === row.code)?.price ?? 0)}
                    </td>
                    <td className={tdCls}>
                      <Link
                        href={`/services/detail?code=${encodeURIComponent(serviceCodeFor(row, cards))}`}
                        className="text-2xs font-semibold text-brand hover:underline"
                      >
                        فتح الخدمة
                      </Link>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </Panel>

        <div className="grid gap-4 lg:grid-cols-2">
          <Panel
            title="ب) مضاعفات الفئات"
            description="تُطبّق فوق التسعيرة حسب المسافة والمناطق المترابطة."
            actions={<Badge tone="warn">غير مقروء في التطبيق بعد</Badge>}
          >
            <div className="grid grid-cols-3 gap-2">
              {(['intra', 'inter', 'travel'] as const).map((tier) => (
                <Field key={tier} label={tier === 'intra' ? 'داخلي' : tier === 'inter' ? 'خارجي' : 'سفر'}>
                  <input
                    className={inputCls}
                    dir="ltr"
                    inputMode="decimal"
                    value={ruleDraft.tier_multipliers[tier]}
                    onChange={(event) =>
                      setRules({
                        ...ruleDraft,
                        tier_multipliers: { ...ruleDraft.tier_multipliers, [tier]: Number(event.target.value) || 0 },
                      })
                    }
                  />
                </Field>
              ))}
            </div>
            <NotWired>
              التطبيق يطبّق حاليًا ١.٠ / ١.٤ / ٢.٨ كثوابت داخله. القيم هنا محفوظة كإعداد، وتصبح
              نافذة بعد ما يتغيّر التطبيق ليقرأها.
            </NotWired>
          </Panel>

          <Panel
            title="ج) الذروة (Surge)"
            description="نوافذ الساعات التي تُرفع فيها التسعيرة."
            actions={<Badge tone="warn">غير مقروء في التطبيق بعد</Badge>}
          >
            <Toggle
              checked={ruleDraft.surge_enabled}
              onChange={(next) => setRules({ ...ruleDraft, surge_enabled: next })}
              label="تشغيل الذروة"
              hint="التطبيق الحالي يرفع ٢٥٪ بين ٧–١٠ و١٦–٢٠ ثابتًا."
            />
            <div className="mt-2 grid grid-cols-2 gap-2">
              <Field label="مضاعف الذروة (١–٣)">
                <input
                  className={inputCls}
                  dir="ltr"
                  inputMode="decimal"
                  value={ruleDraft.surge_multiplier}
                  onChange={(event) => setRules({ ...ruleDraft, surge_multiplier: Number(event.target.value) || 1 })}
                />
              </Field>
              <Field label="نسبة الضريبة (٠–٢٠٪)">
                <input
                  className={inputCls}
                  dir="ltr"
                  inputMode="decimal"
                  value={ruleDraft.tax_pct}
                  onChange={(event) => setRules({ ...ruleDraft, tax_pct: Number(event.target.value) || 0 })}
                />
              </Field>
            </div>
            <div className="mt-2 flex flex-col gap-1.5">
              {ruleDraft.surge_windows.map((window, index) => (
                <div key={`${window.start}-${index}`} className="flex items-center gap-1.5">
                  <input
                    className={cx(inputCls, 'w-24')}
                    dir="ltr"
                    type="time"
                    aria-label={`بداية نافذة ${index + 1}`}
                    value={window.start}
                    onChange={(event) => {
                      const next = [...ruleDraft.surge_windows];
                      next[index] = { ...window, start: event.target.value };
                      setRules({ ...ruleDraft, surge_windows: next });
                    }}
                  />
                  <input
                    className={cx(inputCls, 'w-24')}
                    dir="ltr"
                    type="time"
                    aria-label={`نهاية نافذة ${index + 1}`}
                    value={window.end}
                    onChange={(event) => {
                      const next = [...ruleDraft.surge_windows];
                      next[index] = { ...window, end: event.target.value };
                      setRules({ ...ruleDraft, surge_windows: next });
                    }}
                  />
                  <input
                    className={cx(inputCls, 'w-20')}
                    dir="ltr"
                    inputMode="decimal"
                    aria-label={`مضاعف نافذة ${index + 1}`}
                    value={window.multiplier}
                    onChange={(event) => {
                      const next = [...ruleDraft.surge_windows];
                      next[index] = { ...window, multiplier: Number(event.target.value) || 1 };
                      setRules({ ...ruleDraft, surge_windows: next });
                    }}
                  />
                  <button
                    type="button"
                    className={ghostCls}
                    onClick={() =>
                      setRules({
                        ...ruleDraft,
                        surge_windows: ruleDraft.surge_windows.filter((_, i) => i !== index),
                      })
                    }
                  >
                    حذف
                  </button>
                </div>
              ))}
              <button
                type="button"
                className={ghostCls}
                onClick={() =>
                  setRules({
                    ...ruleDraft,
                    surge_windows: [...ruleDraft.surge_windows, { start: '12:00', end: '13:00', multiplier: 1.2 }],
                  })
                }
              >
                + نافذة
              </button>
            </div>
          </Panel>
        </div>

        <Panel
          title="د) العمولة والرسوم"
          description="العمولة الفعلية = السعر × (المعدّل الأساسي − خصم المستوى). المستويات تحت تُقرأ فعلًا من جدول المستويات."
          actions={
            <button type="button" className={btnCls} onClick={() => void saveLevels()} disabled={busy === 'levels'}>
              {busy === 'levels' ? 'جارٍ الحفظ…' : 'حفظ المستويات'}
            </button>
          }
        >
          <div className="mb-3 grid gap-2 sm:grid-cols-3">
            <Field label="المعدّل الأساسي للعمولة (٠–٣٠٪)">
              <input
                className={inputCls}
                dir="ltr"
                inputMode="decimal"
                value={commissionDraft}
                onChange={(event) => setCommissionRate(Number(event.target.value) || 0)}
              />
            </Field>
            <Field label="رسم الإلغاء (ج.م)">
              <input
                className={inputCls}
                dir="ltr"
                inputMode="decimal"
                value={ruleDraft.cancellation_fee}
                onChange={(event) => setRules({ ...ruleDraft, cancellation_fee: Number(event.target.value) || 0 })}
              />
            </Field>
            <Field label="رسم الانتظار (ج.م)">
              <input
                className={inputCls}
                dir="ltr"
                inputMode="decimal"
                value={ruleDraft.waiting_fee}
                onChange={(event) => setRules({ ...ruleDraft, waiting_fee: Number(event.target.value) || 0 })}
              />
            </Field>
          </div>
          <div className="mt-3 overflow-x-auto">
            <div className="mb-2 text-xs font-semibold text-ink">
              رسوم الخدمة لكل خدمة (ج.م لكل طلب)
            </div>
            <table className={tableCls}>
              <thead>
                <tr className="border-b border-line">
                  <th className={thCls}>الخدمة</th>
                  <th className={thCls}>رسم الخدمة</th>
                </tr>
              </thead>
              <tbody>
                {serviceFeeRows.map((row) => (
                  <tr key={row.code} className="border-b border-line/60">
                    <td className={tdCls}>{row.name}</td>
                    <td className={tdCls}>
                      <input
                        className={cx(inputCls, 'w-24')}
                        dir="ltr"
                        inputMode="decimal"
                        value={serviceFeeDraft[row.code] ?? 0}
                        onChange={(event) =>
                          setServiceFees({
                            ...serviceFeeDraft,
                            [row.code]: Number(event.target.value) || 0,
                          })
                        }
                      />
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
            <div className="mt-2 text-xs text-ink-muted">
              صف واحد للإعداد، مفتاح لكل خدمة، يقرأه التطبيق ودالة الرسوم في قاعدة البيانات.
            </div>
          </div>

          <div className="mt-3 overflow-x-auto">
            <table className={tableCls}>
              <thead>
                <tr className="border-b border-line">
                  <th className={thCls}>إضافة الشحن</th>
                  <th className={thCls}>رسم ثابت (ج.م)</th>
                  <th className={thCls}>نسبة من الطلب</th>
                </tr>
              </thead>
              <tbody>
                {SHIPPING_ADDON_LABELS.map((addon) => (
                  <tr key={addon.key} className="border-b border-line/60">
                    <td className={tdCls}>{addon.label}</td>
                    <td className={tdCls}>
                      <input
                        className={cx(inputCls, 'w-24')}
                        dir="ltr"
                        inputMode="decimal"
                        value={addonDraft[addon.key]?.fixed_fee ?? 0}
                        onChange={(event) =>
                          patchAddon(addon.key, { fixed_fee: Number(event.target.value) || 0 })
                        }
                      />
                    </td>
                    <td className={tdCls}>
                      <input
                        className={cx(inputCls, 'w-24')}
                        dir="ltr"
                        inputMode="decimal"
                        value={addonDraft[addon.key]?.percent_fee ?? 0}
                        onChange={(event) =>
                          patchAddon(addon.key, { percent_fee: Number(event.target.value) || 0 })
                        }
                      />
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
            <div className="mt-2 text-xs text-ink-muted">
              النسبة تُكتب ككسر: 0.01 يعني ١٪. دي رسوم الشحن الإضافية اللي يقرأها التطبيق.
            </div>
          </div>

          <div className="mb-3 rounded-sm border border-line bg-canvas px-3 py-2 text-xs text-ink-muted">
            المعدّل الأساسي هو صف <code>commission_rides</code> نفسه: الدالة{' '}
            <code>company_commission_rate()</code> تقرأه، وشاشة الكابتن في التطبيق تقرأه. تعديله هنا
            يعدّل ما يُخصم فعلًا — لا نسخة ثانية في أي مكان.
          </div>

          <div className="mt-3 overflow-x-auto">
            <table className={tableCls}>
              <thead>
                <tr className="border-b border-line">
                  <th className={thCls}>المستوى</th>
                  <th className={thCls}>أقل رحلات</th>
                  <th className={thCls}>أقصى شكاوى</th>
                  <th className={thCls}>خصم العمولة (نقطة)</th>
                  <th className={thCls}>العمولة النهائية</th>
                </tr>
              </thead>
              <tbody>
                {levelDraft.map((level, index) => {
                  const sameName = levelDraft.filter((other) => other.name.trim() === level.name.trim()).length;
                  return (
                  <tr key={level.id} className="border-b border-line/60">
                    <td className={tdCls}>
                      <input
                        className={cx(inputCls, 'w-32')}
                        aria-label={`اسم المستوى ${level.name}`}
                        value={level.name}
                        onChange={(event) => {
                          const next = [...levelDraft];
                          next[index] = { ...level, name: event.target.value };
                          setLevels(next);
                        }}
                      />
                      {sameName > 1 ? (
                        <Badge tone="warn">
                          {`الاسم ده متكرر ${sameName} مرات — صف واحد لكل مستوى`}
                        </Badge>
                      ) : null}
                    </td>
                    <td className={tdCls}>
                      <input
                        className={cx(inputCls, 'w-24')}
                        dir="ltr"
                        inputMode="numeric"
                        value={level.min_trips}
                        onChange={(event) => {
                          const next = [...levelDraft];
                          next[index] = { ...level, min_trips: Number(event.target.value) || 0 };
                          setLevels(next);
                        }}
                      />
                    </td>
                    <td className={tdCls}>
                      <input
                        className={cx(inputCls, 'w-24')}
                        dir="ltr"
                        inputMode="numeric"
                        value={level.max_complaints}
                        onChange={(event) => {
                          const next = [...levelDraft];
                          next[index] = { ...level, max_complaints: Number(event.target.value) || 0 };
                          setLevels(next);
                        }}
                      />
                    </td>
                    <td className={tdCls}>
                      <input
                        className={cx(inputCls, 'w-24')}
                        dir="ltr"
                        inputMode="decimal"
                        value={level.commission_discount}
                        onChange={(event) => {
                          const next = [...levelDraft];
                          next[index] = { ...level, commission_discount: Number(event.target.value) || 0 };
                          setLevels(next);
                        }}
                      />
                    </td>
                    <td className={cx(tdCls, 'font-semibold text-brand')}>
                      {`${Math.max(0, commissionDraft - Number(level.commission_discount))}٪`}
                    </td>
                  </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
        </Panel>

        <Panel
          title="هـ) أسعار المدارس — نشر جماعي"
          description="السعر الحقيقي لكل مدرسة محفوظ في سجلها في صفحة المدارس. اللي هنا أداة نشر: نفس القيم على كل المدارس مرة واحدة، وبتلغي أي سعر مخصّص."
          actions={
            <ConfirmButton
              label={busy === 'school' ? 'جارٍ التطبيق…' : 'تطبيق على كل المدارس'}
              title="تطبيق الأسعار على كل المدارس"
              message="سيتم استبدال أسعار كل المدارس المسجّلة بالقيم أعلاه."
              tone="primary"
              confirmLabel="تطبيق"
              disabled={busy === 'school'}
              onConfirm={applySchoolPricing}
            />
          }
        >
          <div className="grid gap-2 sm:grid-cols-3">
            {(
              [
                ['monthly_price', 'شهري'],
                ['quarterly_price', 'ربع سنوي'],
                ['annual_price', 'سنوي'],
                ['sibling_discount_second', 'خصم الأخ الثاني (٪)'],
                ['sibling_discount_third', 'خصم الأخ الثالث (٪)'],
                ['registration_fee', 'رسم التسجيل'],
              ] as const
            ).map(([key, label]) => (
              <Field key={key} label={label}>
                <input
                  className={inputCls}
                  dir="ltr"
                  inputMode="decimal"
                  value={school[key]}
                  onChange={(event) => setSchool({ ...school, [key]: event.target.value })}
                />
              </Field>
            ))}
          </div>
        </Panel>

        <div className="flex flex-wrap items-center gap-2">
          <button type="button" className={btnCls} onClick={() => void saveRules()} disabled={busy === 'rules'}>
            {busy === 'rules' ? 'جارٍ الحفظ…' : 'حفظ قواعد التسعير (ب + ج + د)'}
          </button>
          <button
            type="button"
            className={ghostCls}
            onClick={() => {
              setRules(DEFAULT_RULES);
              toast.push('تمت استعادة القيم الافتراضية — اضغط حفظ لتطبيقها');
            }}
          >
            استعادة الافتراضي
          </button>
        </div>
      </div>
    </>
  );
}
