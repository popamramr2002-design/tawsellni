'use client';

import { useCallback, useEffect, useMemo, useState } from 'react';
import { getSupabase } from '@/lib/supabase';
import { classKeyForName } from '@/lib/catalogue';
import { readSetting } from '@/lib/settings';
import { money } from '@/lib/format';
import { Badge, EmptyState, ErrorState, PageHeader, Panel, Skeleton, Switch, cx } from '@/components/kit';
import { Notice } from '@/components/ui';
import { useToast } from '@/components/toast';

/**
 * الأسعار — سعر كل نوع مركبة جوه كل نوع خدمة.
 *
 * The app reads `service_vehicle_types` for the vehicles a service offers and the
 * fare of each (`VehicleTypesRepository.serviceOffers`). Until this page existed
 * nothing in the panel showed those rows: `service_types` carries one fare per
 * service, and `service_vehicle_types` carries a fare per vehicle inside that
 * service — two places, and the second one was invisible.
 *
 * That invisibility is what let ملاكي، موتوسكيل، توك توك، تروسيكل and نص نقل all
 * sit on `inside_city` at 12.00 + 6.50 without anybody seeing it: five rows that
 * look correct one at a time. The page warns on any service where two vehicle
 * classes carry the same numbers, because that is a copy that was never priced.
 *
 * 25 Dec, measured against production: **these rows do not price a ride.** The
 * money path is `request_fare()`, which reads `service_types` only; the function
 * that would use these rows, `resolved_class_fare()`, has no callers. On a 7 km,
 * 20 minute inside-city trip `request_fare` returns 77.50 for موتوسكيل, ملاكي,
 * توك توك and فان alike. The rows still decide what a class card shows, so the
 * page stays — with the truth printed on it.
 *
 * Nothing here is filled in or guessed: a price is whatever the row says, and a
 * save writes exactly the fields that were edited.
 */

type ServiceRow = { id: string; code: string; name_ar: string; sort_order: number; active: boolean };
type ServiceType = {
  id: string;
  code: string;
  name: string;
  scope: string;
  variants?: string[] | null;
  base_fare: number | null;
  per_km: number | null;
  min_fare: number | null;
  active: boolean;
  sort_order: number;
  service_id: string | null;
};
type VehicleType = { key: string; name_ar: string; sort_order: number; active: boolean };
type Fare = {
  service_type_id: string;
  vehicle_type_key: string;
  base_fare: number | null;
  per_km: number | null;
  min_fare: number | null;
  sort_order: number;
  active: boolean;
};

type Draft = { base_fare: string; per_km: string; min_fare: string; active: boolean };
/** The legacy column: `vehicle_details['<scope code>:<class name>'].base_fare`. */
type LegacyDetails = Record<string, { base_fare?: number }>;

const cleanVariantsOf = (type: { variants?: string[] | null }): string[] =>
  (type.variants ?? []).map((name) => name.trim()).filter(Boolean);

const keyOf = (f: { service_type_id: string; vehicle_type_key: string }) =>
  `${f.service_type_id}:${f.vehicle_type_key}`;

const asDraft = (f: Fare): Draft => ({
  base_fare: f.base_fare == null ? '' : String(f.base_fare),
  per_km: f.per_km == null ? '' : String(f.per_km),
  min_fare: f.min_fare == null ? '' : String(f.min_fare),
  active: f.active,
});

const sameNumbers = (a: Fare, b: Fare) =>
  Number(a.base_fare ?? 0) === Number(b.base_fare ?? 0) &&
  Number(a.per_km ?? 0) === Number(b.per_km ?? 0) &&
  Number(a.min_fare ?? 0) === Number(b.min_fare ?? 0);

/** Groups of classes in one service that carry identical numbers. */
const identicalGroups = (fares: Fare[]): Fare[][] => {
  const groups: Fare[][] = [];
  const used = new Set<string>();
  for (const fare of fares) {
    if (used.has(keyOf(fare))) continue;
    const group = fares.filter((other) => !used.has(keyOf(other)) && sameNumbers(fare, other));
    if (group.length > 1) {
      group.forEach((g) => used.add(keyOf(g)));
      groups.push(group);
    } else {
      used.add(keyOf(fare));
    }
  }
  return groups;
};

export default function PricesPage() {
  const toast = useToast();
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [services, setServices] = useState<ServiceRow[]>([]);
  const [types, setTypes] = useState<ServiceType[]>([]);
  const [vehicles, setVehicles] = useState<VehicleType[]>([]);
  const [fares, setFares] = useState<Fare[]>([]);
  const [legacy, setLegacy] = useState<LegacyDetails>({});
  const [drafts, setDrafts] = useState<Record<string, Draft>>({});
  const [saving, setSaving] = useState<string | null>(null);
  const [search, setSearch] = useState('');
  const [showAll, setShowAll] = useState(false);

  const load = useCallback(async () => {
    const sb = getSupabase();
    if (!sb) {
      setError('مفيش اتصال بقاعدة البيانات. راجع إعدادات اللوحة.');
      setLoading(false);
      return;
    }
    setLoading(true);
    const [svc, st, vt, svt] = await Promise.all([
      sb.from('services').select('id, code, name_ar, sort_order, active').order('sort_order'),
      sb
        .from('service_types')
        .select('id, code, name, scope, variants, base_fare, per_km, min_fare, active, sort_order, service_id')
        .order('sort_order'),
      sb.from('vehicle_types').select('key, name_ar, sort_order, active').order('sort_order'),
      sb
        .from('service_vehicle_types')
        .select('service_type_id, vehicle_type_key, base_fare, per_km, min_fare, sort_order, active')
        .order('sort_order'),
    ]);
    // The legacy fare column: the app still reads it, so a class can carry two
    // different numbers in two places. The matrix shows both.
    const legacyDetails = await readSetting<LegacyDetails>('vehicle_details', {});
    setLegacy(legacyDetails);
    const firstError = svc.error ?? st.error ?? vt.error ?? svt.error;
    if (firstError) {
      setError(`تعذّر تحميل الأسعار: ${firstError.message}`);
      setLoading(false);
      return;
    }
    setServices((svc.data ?? []) as ServiceRow[]);
    setTypes((st.data ?? []) as ServiceType[]);
    setVehicles((vt.data ?? []) as VehicleType[]);
    const rows = (svt.data ?? []) as Fare[];
    setFares(rows);
    setDrafts(Object.fromEntries(rows.map((r) => [keyOf(r), asDraft(r)])));
    setError(null);
    setLoading(false);
  }, []);

  useEffect(() => {
    void load();
  }, [load]);

  const vehicleByKey = useMemo(
    () => Object.fromEntries(vehicles.map((v) => [v.key, v])),
    [vehicles],
  );
  const serviceById = useMemo(() => Object.fromEntries(services.map((s) => [s.id, s])), [services]);
  // Grouping keys by service code, so the heading needs the map keyed by code.
  const serviceByCode = useMemo(
    () => Object.fromEntries(services.map((s) => [s.code, s])),
    [services],
  );

  /** Service → its service types, in the panel's own order. */
  const grouped = useMemo(() => {
    const byService = new Map<string, ServiceType[]>();
    for (const t of types) {
      const parentCode = (t.service_id ? serviceById[t.service_id]?.code : null) ?? t.code;
      if (!byService.has(parentCode)) byService.set(parentCode, []);
      byService.get(parentCode)!.push(t);
    }
    return byService;
  }, [types, serviceById]);

  const faresFor = useCallback(
    (serviceTypeId: string) =>
      fares
        .filter((f) => f.service_type_id === serviceTypeId)
        .sort(
          (a, b) =>
            a.sort_order - b.sort_order || a.vehicle_type_key.localeCompare(b.vehicle_type_key),
        ),
    [fares],
  );

  const dirtyKeys = useMemo(
    () =>
      fares
        .filter((f) => {
          const d = drafts[keyOf(f)];
          if (!d) return false;
          const original = asDraft(f);
          return (
            d.base_fare !== original.base_fare ||
            d.per_km !== original.per_km ||
            d.min_fare !== original.min_fare ||
            d.active !== original.active
          );
        })
        .map(keyOf),
    [fares, drafts],
  );

  const setField = (key: string, field: keyof Draft, value: string | boolean) => {
    setDrafts((prev) => ({ ...prev, [key]: { ...prev[key], [field]: value } }));
  };

  const invalid = (d: Draft): string | null => {
    for (const field of ['base_fare', 'per_km', 'min_fare'] as const) {
      const raw = d[field].trim();
      if (raw === '') continue;
      const n = Number(raw);
      if (!Number.isFinite(n)) return 'الأرقام بس، من غير حروف.';
      if (n < 0) return 'مفيش سعر بالسالب.';
    }
    return null;
  };

  const save = async (fare: Fare) => {
    const sb = getSupabase();
    const key = keyOf(fare);
    const draft = drafts[key];
    if (!sb || !draft) return;
    const problem = invalid(draft);
    if (problem) {
      toast.error(problem);
      return;
    }
    setSaving(key);
    const num = (v: string) => (v.trim() === '' ? null : Number(v.trim()));
    const vehicleName = vehicleByKey[fare.vehicle_type_key]?.name_ar ?? fare.vehicle_type_key;
    const type = types.find((t) => t.id === fare.service_type_id);
    const parentCode = (type?.service_id ? serviceById[type.service_id]?.code : null) ?? type?.code;
    const serviceName = parentCode ? serviceByCode[parentCode]?.name_ar ?? parentCode : '';
    const rowLabel = `${vehicleName}${serviceName ? ` · ${serviceName}` : ''}${
      type ? ` · ${type.name}` : ''
    }`;
    const { error: err } = await sb
      .from('service_vehicle_types')
      .update({
        base_fare: num(draft.base_fare),
        per_km: num(draft.per_km),
        min_fare: num(draft.min_fare),
        active: draft.active,
        updated_at: new Date().toISOString(),
      })
      .eq('service_type_id', fare.service_type_id)
      .eq('vehicle_type_key', fare.vehicle_type_key);
    setSaving(null);
    if (err) {
      // A generic failure hides which row and which column, which is the same
      // mistake that let a missing column sit in the app for a night.
      const column =
        err.code === '42703' || /column .* does not exist/i.test(err.message)
          ? 'عمود في الصف مش موجود في الجدول'
          : err.code === '23502'
            ? 'عمود مطلوب فاضي'
            : err.code === '22P02'
              ? 'قيمة مش مقبولة في عمود'
              : '';
      toast.error(
        `ماحفظش ${rowLabel}${column ? ` — ${column}` : ''}: ${err.message} — السعر القديم لسه زي ما هو`,
      );
      return;
    }
    // Say exactly what changed, on which row: «تم الحفظ» hides a wrong edit
    // until a customer finds it.
    const before = asDraft(fare);
    const moved: string[] = [];
    if (draft.base_fare !== before.base_fare) {
      moved.push(`الأجرة الأساسية بقت ${money(num(draft.base_fare) ?? 0)}`);
    }
    if (draft.per_km !== before.per_km) {
      moved.push(`سعر الكيلومتر بقى ${money(num(draft.per_km) ?? 0)}`);
    }
    if (draft.min_fare !== before.min_fare) {
      moved.push(`أقل أجرة بقت ${money(num(draft.min_fare) ?? 0)}`);
    }
    if (draft.active !== before.active) {
      moved.push(draft.active ? 'الفئة اتفعّلت' : 'الفئة اتقفلت');
    }
    toast.success(
      `${rowLabel}: ${moved.length > 0 ? moved.join('، ') : 'اتحفظ من غير تغيير في الأرقام'}`,
    );
    setFares((prev) =>
      prev.map((f) =>
        keyOf(f) === key
          ? {
              ...f,
              base_fare: num(draft.base_fare),
              per_km: num(draft.per_km),
              min_fare: num(draft.min_fare),
              active: draft.active,
            }
          : f,
      ),
    );
  };

  const visibleServices = useMemo(() => {
    const q = search.trim();
    return [...grouped.entries()]
      .filter(([, list]) => {
        if (!showAll && list.every((t) => !t.active)) return false;
        if (!q) return true;
        return list.some(
          (t) =>
            t.name.includes(q) ||
            t.code.includes(q) ||
            faresFor(t.id).some((f) =>
              (vehicleByKey[f.vehicle_type_key]?.name_ar ?? f.vehicle_type_key).includes(q),
            ),
        );
      })
      .sort((a, b) => {
        const order = (code: string) => serviceByCode[code]?.sort_order ?? 999;
        return order(a[0]) - order(b[0]);
      });
  }, [grouped, search, showAll, faresFor, vehicleByKey, serviceByCode]);

  const identicalCount = useMemo(
    () => types.reduce((sum, t) => sum + identicalGroups(faresFor(t.id)).length, 0),
    [types, faresFor],
  );

  /**
   * The legacy `vehicle_details` fare for this class, when it disagrees with the
   * class row. Two numbers for one price is how the app and the panel drift.
   */
  const legacyMismatch = (type: ServiceType, vehicleName: string, fare: Fare): number | null => {
    const row = legacy[`${type.code}:${vehicleName}`];
    if (!row || row.base_fare == null || fare.base_fare == null) return null;
    return Number(row.base_fare) === Number(fare.base_fare) ? null : Number(row.base_fare);
  };

  /** Classes the scope offers in `variants` with no fare row at all. */
  const missingClasses = (type: ServiceType, rows: Fare[]): string[] => {
    const present = new Set(rows.map((row) => row.vehicle_type_key));
    return cleanVariantsOf(type).filter((name) => {
      const key = classKeyForName(name);
      return key !== null && !present.has(key);
    });
  };

  if (loading) {
    return (
      <>
        <PageHeader title="مصفوفة الأسعار" subtitle="كل نوع خدمة، وكل فئة مركبة تحته." />
        <Panel>
          <Skeleton className="h-32 w-full" />
        </Panel>
      </>
    );
  }

  return (
    <>
      <Notice tone="error">
        <strong>المصفوفة دي مش بتحدد سعر أي مشوار دلوقتي.</strong> السعر اللي العميل بيدفعه بيتحسب من
        صف الخدمة نفسه، وكل الفئات بتتدفع بنفس الرقم: مشوار ٧ كم في ٢٠ دقيقة بيتحسب ٧٧٫٥٠ جنيه
        للموتوسيكل والملاكي والتوك توك والفان زي بعض. الدالة اللي كانت هتستخدم الأرقام دي محدش
        بينداها. لحد ما التصليح ينزل: عدّل السعر من «التسعير والعمولة»، والأرقام هنا بتتحكم في شكل
        الكارت في التطبيق بس.
      </Notice>

      <PageHeader
        title="مصفوفة الأسعار"
        subtitle="كل نوع خدمة في صف، وكل فئة مركبة تحته: الأجرة الأساسية، سعر الكيلومتر، وأقل أجرة. الأرقام دي بتظهر على كارت العربية في التطبيق."
        actions={
          <button type="button" className="btn btn-ghost" onClick={() => void load()}>
            تحديث
          </button>
        }
        meta={
          <>
            <Badge tone="neutral">{fares.length} سعر مسجّل</Badge>
            {dirtyKeys.length > 0 ? <Badge tone="warn">{dirtyKeys.length} تعديل مش محفوظ</Badge> : null}
            {identicalCount > 0 ? (
              <Badge tone="danger">{identicalCount} مجموعة أسعارها متطابقة</Badge>
            ) : null}
          </>
        }
      />

      {error ? <ErrorState message={error} onRetry={() => void load()} /> : null}

      <p className="panel-note" style={{ lineHeight: 1.9, marginBottom: 10 }}>
        <strong>كل خدمة بأسعارها لوحدها:</strong> تغيير سعر الموتوسكيل في التوصيل مش بيغيّر سعره في
        الشحن. كل صف تحت بيسري على نوع الخدمة اللي في كارته بس.
      </p>

      <div className="row" style={{ gap: 10, alignItems: 'center', marginBottom: 12 }}>
        <input
          type="search"
          className="input"
          placeholder="ابحث بخدمة أو نوع مركبة…"
          value={search}
          onChange={(e) => setSearch(e.target.value)}
          aria-label="بحث في الأسعار"
          style={{ maxWidth: 320 }}
        />
        <label className="row" style={{ gap: 6, fontSize: 'var(--fs-sm)' }}>
          <input type="checkbox" checked={showAll} onChange={(e) => setShowAll(e.target.checked)} />
          اعرض الأنواع المقفولة كمان
        </label>
      </div>

      {visibleServices.length === 0 ? (
        <Panel>
          <EmptyState icon="🔎" title="مفيش نتائج" message="جرّب اسم خدمة أو نوع مركبة تاني." />
        </Panel>
      ) : null}

      {visibleServices.map(([serviceCode, serviceTypes]) => {
        const serviceName = serviceByCode[serviceCode]?.name_ar ?? serviceCode;
        return (
          <section key={serviceCode} style={{ marginBottom: 18 }}>
            <h2 style={{ fontSize: 'var(--fs-md)', margin: '0 0 8px' }}>
              {serviceName}{' '}
              <span style={{ color: 'var(--muted)', fontSize: 'var(--fs-sm)' }}>
                ({serviceTypes.length} نوع خدمة)
              </span>
            </h2>
            {serviceTypes.map((type) => {
              const rows = faresFor(type.id);
              const missing = missingClasses(type, rows);
              const groups = identicalGroups(rows);
              const identicalKeys = new Set(groups.flat().map(keyOf));
              return (
                <Panel
                  key={type.id}
                  title={type.name}
                  description={
                    type.base_fare == null
                      ? 'النوع ده ملوش سعر عام مسجّل، فالسعر بييجي من صفوف المركبات تحت.'
                      : `السعر العام للنوع: ${money(type.base_fare)} + ${money(
                          type.per_km ?? 0,
                        )}/كم، أقل أجرة ${money(type.min_fare ?? 0)}.`
                  }
                  actions={type.active ? null : <Badge tone="warn">نوع الخدمة مقفول</Badge>}
                >
                  {groups.length > 0 ? (
                    <Notice tone="warn">
                      {groups
                        .map(
                          (group) =>
                            `${group
                              .map(
                                (f) => vehicleByKey[f.vehicle_type_key]?.name_ar ?? f.vehicle_type_key,
                              )
                              .join('، ')} بنفس السعر (${money(group[0].base_fare ?? 0)} + ${money(
                              group[0].per_km ?? 0,
                            )}/كم)`,
                        )
                        .join(' · ')}{' '}
                      — السعر واحد لكل الفئات دي، وده غالبًا نسخة ما اتسعّرتش.
                    </Notice>
                  ) : null}

                  {missing.length > 0 ? (
                    <Notice tone="warn">
                      {`الفئات دي في النوع ومفيش لها صف سعر: ${missing.join('، ')}. التطبيق مش هيعرضها لحد ما يبقى لها صف.`}
                    </Notice>
                  ) : null}

                  {rows.length === 0 ? (
                    <EmptyState
                      icon="🚗"
                      title="مفيش مركبات على النوع ده"
                      message="مفيش صف سعر لأي فئة في النوع ده، فالتطبيق مش هيعرضه."
                    />
                  ) : (
                    <div className="table-wrap">
                      <table className="table">
                        <thead>
                          <tr>
                            <th>المركبة</th>
                            <th>الأجرة الأساسية</th>
                            <th>سعر الكيلومتر</th>
                            <th>أقل أجرة</th>
                            <th>مفعّلة</th>
                            <th />
                          </tr>
                        </thead>
                        <tbody>
                          {rows.map((fare) => {
                            const key = keyOf(fare);
                            const draft = drafts[key] ?? asDraft(fare);
                            const dirty = dirtyKeys.includes(key);
                            const problem = invalid(draft);
                            const vehicleName =
                              vehicleByKey[fare.vehicle_type_key]?.name_ar ?? fare.vehicle_type_key;
                            return (
                              <tr key={key} className={cx(dirty && 'row-new')}>
                                <td data-label="المركبة">
                                  {vehicleName}
                                  <div className="flex flex-wrap gap-1">
                                    {fare.base_fare == null && fare.per_km == null && fare.min_fare == null ? (
                                      <Badge tone="neutral">بيورث سعر النوع</Badge>
                                    ) : (
                                      <Badge tone="ok">معدّل</Badge>
                                    )}
                                    {!fare.active ? <Badge tone="neutral">مقفولة</Badge> : null}
                                    {identicalKeys.has(key) ? (
                                      <Badge tone="warn">سعر متطابق مع فئة تانية</Badge>
                                    ) : null}
                                    {legacyMismatch(type, vehicleName, fare) ? (
                                      <Badge tone="danger">
                                        {`رقمين: الصف ${money(Number(fare.base_fare))} · العمود القديم ${money(
                                          Number(legacyMismatch(type, vehicleName, fare)),
                                        )}`}
                                      </Badge>
                                    ) : null}
                                  </div>
                                </td>
                                <td data-label="الأجرة الأساسية">
                                  <input
                                    className="input"
                                    inputMode="decimal"
                                    dir="ltr"
                                    value={draft.base_fare}
                                    onChange={(e) => setField(key, 'base_fare', e.target.value)}
                                    aria-label={`الأجرة الأساسية لـ${vehicleName}`}
                                    style={{ maxWidth: 110 }}
                                  />
                                </td>
                                <td data-label="سعر الكيلومتر">
                                  <input
                                    className="input"
                                    inputMode="decimal"
                                    dir="ltr"
                                    value={draft.per_km}
                                    onChange={(e) => setField(key, 'per_km', e.target.value)}
                                    aria-label={`سعر الكيلومتر لـ${vehicleName}`}
                                    style={{ maxWidth: 110 }}
                                  />
                                </td>
                                <td data-label="أقل أجرة">
                                  <input
                                    className="input"
                                    inputMode="decimal"
                                    dir="ltr"
                                    value={draft.min_fare}
                                    onChange={(e) => setField(key, 'min_fare', e.target.value)}
                                    aria-label={`أقل أجرة لـ${vehicleName}`}
                                    style={{ maxWidth: 110 }}
                                  />
                                </td>
                                <td data-label="مفعّلة">
                                  <Switch
                                    checked={draft.active}
                                    onChange={(next) => setField(key, 'active', next)}
                                    label={`تفعيل ${vehicleName}`}
                                    size="sm"
                                  />
                                </td>
                                <td>
                                  <button
                                    type="button"
                                    className={cx('btn', dirty ? '' : 'btn-quiet', 'btn-sm')}
                                    disabled={!dirty || !!problem || saving === key}
                                    onClick={() => void save(fare)}
                                  >
                                    {saving === key ? 'بيحفظ…' : dirty ? 'حفظ' : 'محفوظ'}
                                  </button>
                                  {problem ? (
                                    <div style={{ color: 'var(--danger)', fontSize: 'var(--fs-xs)' }}>
                                      {problem}
                                    </div>
                                  ) : null}
                                </td>
                              </tr>
                            );
                          })}
                        </tbody>
                      </table>
                    </div>
                  )}
                </Panel>
              );
            })}
          </section>
        );
      })}

      <p className="panel-note">
        الحفظ بيكتب على صف الفئة بس. سعر النوع العام بيتعدّل من صفحة التسعير.
      </p>
    </>
  );
}
