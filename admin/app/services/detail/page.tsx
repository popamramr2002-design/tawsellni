'use client';

import Link from 'next/link';
import { money } from '@/lib/format';
import { useRouter, useSearchParams } from 'next/navigation';
import { Suspense, useMemo, useState } from 'react';
import {
  BackLink,
  EmptyState,
  ErrorState,
  PageHeader,
  Panel,
  Skeleton,
  Toggle,
  btnCls,
  cx,
  ghostCls,
  inputCls,
} from '@/components/kit';
import { CatalogTabs } from '@/components/catalog-tabs';
import { ServiceWorkspace, type FareDraft, type VehicleDraft } from '@/components/service-details';
import { useToast } from '@/components/toast';
import {
  buildVehicleOptions,
  estimatedScopeFare,
  knownVehicleNames,
  loadServiceCards,
  loadServiceTypes,
  classKeyForName,
  loadClassFares,
  loadSettingsBundle,
  loadVehicleTypes,
  normalizeLabel,
  scopesForCard,
  splitCards,
  vehicleOptionVisible,
  type ClassFare,
  type ServiceCard,
  type ServiceType,
  type VehicleDetail,
  type VehicleOption,
} from '@/lib/catalogue';
import { requireClient } from '@/lib/settings';
import { useAsync } from '@/lib/use-async';

type FareDrafts = Record<string, FareDraft>;
type VariantDrafts = Record<string, string[]>;
type VehicleDrafts = Record<string, VehicleDraft>;
type Art = { image?: string; icon?: string };

type Loaded = {
  cards: ServiceCard[];
  types: ServiceType[];
  details: Record<string, VehicleDetail>;
  options: Record<string, VehicleOption>;
  art: Record<string, Art>;
  /** The class rows a captain is actually matched against. */
  classRows: ClassFare[];
  vehicleTypes: { key: string; name_ar: string }[];
};

const loadCatalog = async (): Promise<Loaded> => {
  const [cards, types, settings, classRows, vehicleTypes] = await Promise.all([
    loadServiceCards(),
    loadServiceTypes(),
    loadSettingsBundle(),
    loadClassFares(),
    loadVehicleTypes(),
  ]);
  return {
    cards,
    types,
    details: settings.details,
    options: settings.options,
    art: settings.art as Record<string, Art>,
    classRows,
    vehicleTypes,
  };
};

const emptyFareDrafts = (types: ServiceType[]): FareDrafts =>
  Object.fromEntries(
    types.map((row) => [
      row.id,
      {
        name: row.name,
        base_fare: String(row.base_fare ?? 0),
        per_km: String(row.per_km ?? 0),
        per_min: String(row.per_min ?? 0),
        min_fare: String(row.min_fare ?? 0),
        hourly_rate: String(row.hourly_rate ?? 0),
        active: row.active,
      },
    ]),
  );

/**
 * The classes a scope offers, read from `service_vehicle_types`.
 *
 * It used to be `service_types.variants`: a second list, kept by hand, that the
 * captain's matching never read. Two lists that agree today are a defect — the
 * panel showed one and the app obeyed the other — so the class list is now the
 * rows themselves, in the order they were added.
 */
const baselineVariants = (
  rows: ServiceType[],
  classRows: ClassFare[],
  vehicleTypes: { key: string; name_ar: string }[],
): VariantDrafts => {
  const nameOf = (key: string): string =>
    vehicleTypes.find((type) => type.key === key)?.name_ar ?? key;
  return Object.fromEntries(
    rows.map((row) => [
      row.id,
      classRows
        .filter((classRow) => classRow.service_type_id === row.id)
        .map((classRow) => nameOf(classRow.vehicle_type_key)),
    ]),
  );
};

const faresDirty = (drafts: FareDrafts, types: ServiceType[]): boolean =>
  types.some((row) => {
    const draft = drafts[row.id];
    if (!draft) return false;
    return (
      draft.base_fare !== String(row.base_fare ?? 0) ||
      draft.per_km !== String(row.per_km ?? 0) ||
      draft.per_min !== String(row.per_min ?? 0) ||
      draft.min_fare !== String(row.min_fare ?? 0) ||
      draft.hourly_rate !== String(row.hourly_rate ?? 0) ||
      draft.active !== row.active
    );
  });

function ServiceDetailScreen() {
  const router = useRouter();
  const params = useSearchParams();
  const toast = useToast();
  const code = params.get('code') ?? '';
  const [saving, setSaving] = useState(false);
  const [fareDrafts, setFareDrafts] = useState<FareDrafts | null>(null);
  const [variantDrafts, setVariantDrafts] = useState<VariantDrafts | null>(null);
  const [vehicleDrafts, setVehicleDrafts] = useState<VehicleDrafts | null>(null);

  const { data: catalog, loading, error, reload, setData } = useAsync(loadCatalog, []);

  const allCards = useMemo(() => catalog?.cards ?? [], [catalog]);
  const types = useMemo(() => catalog?.types ?? [], [catalog]);
  const card = useMemo(() => {
    if (!catalog) return null;
    const { cards: canonical } = splitCards(catalog.cards);
    return canonical.find((row) => row.code === code) ?? canonical.find((row) => row.id === code) ?? null;
  }, [catalog, code]);

  const scopes = useMemo(
    () => (card && catalog ? scopesForCard(card, allCards, types) : []),
    [card, catalog, allCards, types],
  );
  const ownRows = useMemo(() => scopes.map((scope) => scope.row), [scopes]);
  const suggestions = useMemo(() => knownVehicleNames(types), [types]);
  const fares = useMemo(() => fareDrafts ?? emptyFareDrafts(ownRows), [fareDrafts, ownRows]);
  const variants = useMemo(
    () => variantDrafts ?? baselineVariants(ownRows, catalog?.classRows ?? [], catalog?.vehicleTypes ?? []),
    [variantDrafts, ownRows, catalog],
  );

  const vehicleDraft = (row: ServiceType, name: string): VehicleDraft => {
    const key = `${row.code}:${name}`;
    const stored = vehicleDrafts?.[key];
    if (stored) return stored;
    return {
      description: catalog?.details[key]?.description ?? '',
      visible: vehicleOptionVisible(row, name, catalog?.options ?? {}),
      hourlyRate: catalog?.options[key]?.hourly_rate ?? 0,
    };
  };

  const vehiclesDirty = useMemo(() => {
    if (!catalog) return false;
    return ownRows.some((row) =>
      (variants[row.id] ?? []).some((name) => {
        const key = `${row.code}:${name}`;
        const draft = vehicleDrafts?.[key];
        if (!draft) return false;
        const current = catalog.options[key];
        const description = catalog.details[key]?.description ?? '';
        return (
          draft.visible !== vehicleOptionVisible(row, name, catalog.options) ||
          draft.hourlyRate !== (current?.hourly_rate ?? 0) ||
          draft.description.trim() !== description.trim()
        );
      }),
    );
  }, [catalog, ownRows, variants, vehicleDrafts]);

  // Adding or removing a class writes immediately, so it is not part of this
  // save's dirty state; only the numbers, the switch and the vehicle options are.
  const dirty = faresDirty(fares, ownRows) || vehiclesDirty;

  const patchFare = (row: ServiceType, change: Partial<FareDraft>) => {
    setFareDrafts((current) => {
      const base = current ?? emptyFareDrafts(ownRows);
      const rowDraft = base[row.id] ?? emptyFareDrafts([row])[row.id];
      return { ...base, [row.id]: { ...rowDraft, ...change } };
    });
  };

  /**
   * Adding a class writes the row a captain is matched against, not a name in a
   * list. A name that is not one of `vehicle_types` cannot match anybody, so it
   * is refused here instead of looking like a class that exists.
   */
  const addVariant = async (row: ServiceType, rawName: string) => {
    const name = rawName.trim();
    if (!name || name.includes(':')) return;
    const list = variants[row.id] ?? [];
    if (list.some((item) => normalizeLabel(item) === normalizeLabel(name))) return;
    const key = classKeyForName(name);
    if (!key) {
      toast.error(`«${name}» مش فئة معروفة للكابتن، فمفيش حد هيتطابق معاها.`);
      return;
    }
    const sb = requireClient();
    const { error } = await sb.from('service_vehicle_types').insert({
      service_type_id: row.id,
      vehicle_type_key: key,
      base_fare: null,
      per_km: null,
      per_min: null,
      min_fare: null,
      hourly_rate: null,
      sort_order: list.length + 1,
      active: true,
    });
    if (error) {
      toast.error(`تعذّر إضافة الفئة: ${error.message}`);
      return;
    }
    setVariantDrafts({ ...variants, [row.id]: [...list, name] });
    toast.success(`اتضافت «${name}» لـ«${row.name}» بأسعار موروثة من النطاق.`);
    await reload();
  };

  const removeVariant = async (row: ServiceType, name: string) => {
    const list = variants[row.id] ?? [];
    setVariantDrafts({ ...variants, [row.id]: list.filter((item) => item !== name) });
    const key = classKeyForName(name);
    if (!key) return;
    const sb = requireClient();
    const { error } = await sb
      .from('service_vehicle_types')
      .delete()
      .eq('service_type_id', row.id)
      .eq('vehicle_type_key', key);
    if (error) {
      toast.error(`تعذّر حذف الفئة: ${error.message}`);
      await reload();
      return;
    }
    toast.success(`اتشالت «${name}» من «${row.name}».`);
    await reload();
  };

  const patchVehicle = (row: ServiceType, name: string, change: Partial<VehicleDraft>) => {
    const key = `${row.code}:${name}`;
    setVehicleDrafts((current) => ({
      ...(current ?? {}),
      [key]: { ...vehicleDraft(row, name), ...change },
    }));
  };

  /** The name the rider sees, edited here because this page is the service. */
  const [nameDraft, setNameDraft] = useState<string | null>(null);

  const renameService = async () => {
    if (!card || !catalog || nameDraft === null) return;
    const next = nameDraft.trim();
    if (!next) {
      toast.error('الاسم ما ينفعش يكون فاضي.');
      return;
    }
    if (next === card.name_ar) {
      setNameDraft(null);
      return;
    }
    const sb = requireClient();
    const { error: updateError } = await sb
      .from('services')
      .update({ name_ar: next, updated_at: new Date().toISOString() })
      .eq('id', card.id);
    if (updateError) {
      toast.error(`تعذّر تغيير الاسم: ${updateError.message}`);
      return;
    }
    setData({
      ...catalog,
      cards: catalog.cards.map((row) => (row.id === card.id ? { ...row, name_ar: next } : row)),
    });
    setNameDraft(null);
    toast.success(`الاسم في التطبيق بقى «${next}»`);
  };

  const toggleService = async () => {
    if (!card || !catalog) return;
    const sb = requireClient();
    const next = !card.active;
    const { error: updateError } = await sb
      .from('services')
      .update({ active: next, updated_at: new Date().toISOString() })
      .eq('id', card.id);
    if (updateError) {
      toast.error(`تعذّر تحديث «${card.name_ar}»: ${updateError.message}`);
      return;
    }
    setData({
      ...catalog,
      cards: catalog.cards.map((row) => (row.id === card.id ? { ...row, active: next } : row)),
    });
    toast.success(next ? `تم تفعيل «${card.name_ar}»` : `تم إخفاء «${card.name_ar}» من التطبيق`);
  };

  const save = async () => {
    if (!card || !catalog) return;
    const sb = requireClient();
    const snapshot = catalog;
    const scopesRows = ownRows;

    for (const row of scopesRows) {
      const draft = fares[row.id] ?? emptyFareDrafts([row])[row.id];
      const numbers = [
        draft.base_fare,
        draft.per_km,
        draft.per_min,
        draft.min_fare,
        draft.hourly_rate,
      ].map(Number);
      if (numbers.some((value) => !Number.isFinite(value) || value < 0)) {
        toast.error(`قيمة غير صحيحة في «${row.name}» — كل الأسعار أرقام موجبة.`);
        return;
      }
    }

    setSaving(true);
    try {
      const { data: auth } = await sb.auth.getUser();
      const stamp = new Date().toISOString();

      const nextOptions = buildVehicleOptions(
        snapshot.options,
        scopesRows.map((row) => ({
          row,
          names: variants[row.id] ?? [],
          state: (name) => {
            const draft = vehicleDraft(row, name);
            return { visible: draft.visible, hourlyRate: draft.hourlyRate };
          },
        })),
      );

      const detailValue: Record<string, VehicleDetail> = {};
      for (const row of scopesRows) {
        for (const name of variants[row.id] ?? []) {
          const key = `${row.code}:${name}`;
          const draft = vehicleDraft(row, name);
          const original = snapshot.details[key]?.description ?? '';
          if (draft.description.trim() !== original.trim()) {
            detailValue[key] = {
              ...(snapshot.details[key] ?? {}),
              description: draft.description.trim(),
            };
          }
        }
      }

      const { error: optionError } = await sb.from('app_settings').upsert({
        key: 'vehicle_options',
        value: nextOptions,
        updated_at: stamp,
        updated_by: auth.user?.id ?? null,
      });
      if (optionError) throw new Error(optionError.message);

      const { error: detailError } = await sb.from('app_settings').upsert({
        key: 'vehicle_details',
        value: { ...snapshot.details, ...detailValue },
        updated_at: stamp,
        updated_by: auth.user?.id ?? null,
      });
      if (detailError) throw new Error(detailError.message);

      // Each scope row saves its price, its active switch and its own vehicles.
      for (const row of scopesRows) {
        const draft = fares[row.id] ?? emptyFareDrafts([row])[row.id];
        const numbers = {
          base_fare: Number(draft.base_fare),
          per_km: Number(draft.per_km),
          per_min: Number(draft.per_min),
          min_fare: Number(draft.min_fare),
          hourly_rate: Number(draft.hourly_rate),
        };
        const changed =
          numbers.base_fare !== Number(row.base_fare ?? 0) ||
          numbers.per_km !== Number(row.per_km ?? 0) ||
          numbers.per_min !== Number(row.per_min ?? 0) ||
          numbers.min_fare !== Number(row.min_fare ?? 0) ||
          numbers.hourly_rate !== Number(row.hourly_rate ?? 0) ||
          draft.active !== row.active;
        if (!changed) continue;
        // The class list is not saved here any more: it is the
        // `service_vehicle_types` rows, written the moment a class is added or
        // removed. This save owns the scope's own numbers and its switch.
        const payload = { ...numbers, active: draft.active, updated_at: stamp };
        const { error: fareError } = await sb
          .from('service_types')
          .update(payload)
          .eq('id', row.id);
        if (fareError) throw new Error(fareError.message);
      }

      await reload();
      setFareDrafts(null);
      setVariantDrafts(null);
      setVehicleDrafts(null);
      toast.success(`تم حفظ «${card.name_ar}» ونطاقاتها ومركباتها`);
    } catch (err) {
      toast.error(err instanceof Error ? err.message : 'تعذّر الحفظ');
    } finally {
      setSaving(false);
    }
  };

  if (loading) {
    return (
      <>
        <div className="mb-2">
          <BackLink href="/services" label="الخدمات" />
        </div>
        <PageHeader title="مساحة الخدمة" />
        <CatalogTabs />
        <Skeleton className="h-64" />
      </>
    );
  }

  if (error) {
    return (
      <>
        <div className="mb-2">
          <BackLink href="/services" label="الخدمات" />
        </div>
        <PageHeader title="مساحة الخدمة" />
        <CatalogTabs />
        <Panel>
          <ErrorState message={error} onRetry={reload} />
        </Panel>
      </>
    );
  }

  if (!card || !catalog) {
    return (
      <>
        <div className="mb-2">
          <BackLink href="/services" label="الخدمات" />
        </div>
        <PageHeader title="مساحة الخدمة" />
        <CatalogTabs />
        <Panel>
          <EmptyState
            icon="🧩"
            title="الخدمة غير موجودة"
            message="ربما حُذفت الخدمة أو تغيّر كودها. ارجع إلى قائمة الخدمات واختر خدمة أخرى."
            action={
              <Link href="/services" className={btnCls}>
                قائمة الخدمات
              </Link>
            }
          />
        </Panel>
      </>
    );
  }

  const activeScopes = ownRows.filter((row) => (fares[row.id] ?? { active: row.active }).active).length;
  const totalVehicles = ownRows.reduce((sum, row) => sum + (variants[row.id]?.length ?? 0), 0);
  const visibleVehicles = ownRows.reduce(
    (sum, row) =>
      sum +
      (variants[row.id] ?? []).filter((name) => vehicleDraft(row, name).visible).length,
    0,
  );
  const estimates = ownRows
    .filter((row) => (fares[row.id] ?? { active: row.active }).active)
    .map((row) => estimatedScopeFare(fares[row.id] ?? emptyFareDrafts([row])[row.id]));
  const lowestEstimate = estimates.length > 0 ? Math.min(...estimates) : 0;
  const highestHourly = ownRows.reduce((max, row) => {
    for (const name of variants[row.id] ?? []) {
      const rate = vehicleDraft(row, name).hourlyRate;
      if (rate > max) max = rate;
    }
    return max;
  }, 0);
  const liveOnApp = card.active && activeScopes > 0 && visibleVehicles > 0;

  return (
    <>
      <div className="mb-2">
        <BackLink href="/services" label="الخدمات" />
      </div>
      <PageHeader
        title={card.name_ar}
        subtitle={`كل ما يخص «${card.name_ar}» في مكان واحد: النطاق، أسعاره، مركباته، وسعر كل مركبة. الحفظ هنا يحدّث التطبيق مباشرة.`}
        actions={
          <>
            <Toggle
              checked={card.active}
              onChange={() => void toggleService()}
              label="ظاهرة في التطبيق"
              hint="إخفاء الخدمة يخفيها هي ومركباتها من التطبيق."
            />
            {nameDraft === null ? (
              <button type="button" className={ghostCls} onClick={() => setNameDraft(card.name_ar)}>
                تغيير الاسم
              </button>
            ) : (
              <span className="flex items-center gap-2">
                <input
                  className={inputCls}
                  value={nameDraft}
                  onChange={(event) => setNameDraft(event.target.value)}
                  aria-label="اسم الخدمة في التطبيق"
                />
                <button type="button" className={btnCls} onClick={() => void renameService()}>
                  حفظ الاسم
                </button>
                <button type="button" className={ghostCls} onClick={() => setNameDraft(null)}>
                  إلغاء
                </button>
              </span>
            )}
            <button type="button" className={ghostCls} onClick={() => router.push('/services')}>
              رجوع للقائمة
            </button>
          </>
        }
      />

      <CatalogTabs />

      <div className="svc-page-summary">
        <MiniStat
          label="النطاقات المفعّلة"
          value={`${activeScopes} من ${ownRows.length}`}
          hint="داخل المدينة وخارج المدينة"
          tone="brand"
        />
        <MiniStat
          label="المركبات الظاهرة"
          value={`${visibleVehicles} من ${totalVehicles}`}
          hint="على مستوى كل النطاقات"
          tone="ok"
        />
        <MiniStat
          label="أقل سعر تقديري (10 كم)"
          value={money(lowestEstimate)}
          hint="قبل مضاعف الفئة والذروة"
          tone="info"
        />
        <MiniStat
          label="أعلى سعر ساعة"
          value={highestHourly > 0 ? money(highestHourly) : '—'}
          hint="للرحلات متعددة المحطات"
          tone="warn"
        />
      </div>

      <div className="svc-workspace-grid">
        <div className="min-w-0">
          <ServiceWorkspace
            card={card}
            scopes={scopes}
            fareDrafts={fares}
            onPatchFare={patchFare}
            variantDrafts={variants}
            onAddVariant={addVariant}
            onRemoveVariant={removeVariant}
            vehicleDraft={vehicleDraft}
            onPatchVehicle={patchVehicle}
            vehicleImage={(row, name) => catalog.art[`${row.code}:${name}`]?.image ?? null}
            onOpenVehicle={(name) => `/vehicles/edit?name=${encodeURIComponent(name)}`}
            suggestions={suggestions}
            onSave={() => void save()}
            busy={saving}
            dirty={dirty}
          />
        </div>

        <aside className="flex flex-col gap-3">
          <div className="svc-side-card">
            <h3>هل الخدمة ظاهرة للراكب؟</h3>
            <span className={cx('badge', liveOnApp ? 'badge-ok' : 'badge-warn')}>
              {liveOnApp ? 'نعم — تظهر في التطبيق' : 'لا — لا تظهر الآن'}
            </span>
            <ul className="svc-side-list mt-1">
              <li>
                <span>بطاقة الخدمة</span>
                <strong>{card.active ? 'ظاهرة' : 'مخفية'}</strong>
              </li>
              <li>
                <span>النطاقات المفعّلة</span>
                <strong>
                  {activeScopes} من {ownRows.length}
                </strong>
              </li>
              <li>
                <span>المركبات الظاهرة</span>
                <strong>
                  {visibleVehicles} من {totalVehicles}
                </strong>
              </li>
            </ul>
            <p className="m-0 text-2xs leading-relaxed">
              تظهر الخدمة عندما تكون بطاقتها مفعّلة، وفيها نطاق مفعّل ومركبة ظاهرة واحدة على الأقل.
              بعد الحفظ حدّث التطبيق من الأعلى للأسفل.
            </p>
          </div>

          <div className="svc-side-card">
            <h3>اختصارات</h3>
            <Link href="/vehicles" className="svc-inline-link text-center">
              كتالوج المركبات ومواصفاتها
            </Link>
            <Link href={`/services/edit?id=${card.id}`} className="svc-inline-link text-center">
              تعديل اسم الخدمة وتصنيفها
            </Link>
          </div>
        </aside>
      </div>
    </>
  );
}

function MiniStat({
  label,
  value,
  hint,
  tone,
}: {
  label: string;
  value: string;
  hint: string;
  tone: 'brand' | 'ok' | 'info' | 'warn';
}) {
  return (
    <div className={cx('svc-stat', `tone-${tone}`)}>
      <div className="text-2xs font-semibold text-muted">{label}</div>
      <div className="svc-stat-value text-lg">{value}</div>
      <div className="text-2xs text-muted">{hint}</div>
    </div>
  );
}

export default function ServiceDetailPage() {
  return (
    <Suspense fallback={<Skeleton className="h-64" />}>
      <ServiceDetailScreen />
    </Suspense>
  );
}
