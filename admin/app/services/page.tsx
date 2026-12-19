'use client';

import Link from 'next/link';
import { useMemo, useState } from 'react';
import {
  Badge,
  EmptyState,
  ErrorState,
  Field,
  Modal,
  PageHeader,
  Panel,
  SkeletonTable,
  Tabs,
  btnCls,
  cx,
  ghostCls,
  inputCls,
} from '@/components/kit';
import { ServiceDetailsPanel, type FareDraft, type VehicleDraft } from '@/components/service-details';
import { useToast } from '@/components/toast';
import { ConfirmButton } from '@/components/confirm';
import { CATEGORY_OPTIONS, PRICING_OPTIONS, labelOf } from '@/lib/constants';
import {
  CARD_ALIASES,
  cleanVariants,
  knownVehicleNames,
  loadServiceCards,
  loadServiceTypes,
  loadSettingsBundle,
  normalizeLabel,
  isRideScopeCode,
  rideKeyForName,
  scopesForCard,
  splitCards,
  vehicleOptionVisible,
  type ServiceCard,
  type ServiceScopeRow,
  type ServiceType,
  type VehicleDetail,
  type VehicleOption,
} from '@/lib/catalogue';
import { requireClient } from '@/lib/settings';
import { useAsync } from '@/lib/use-async';

type FareDrafts = Record<string, FareDraft>;
type VariantDrafts = Record<string, string[]>;
type VehicleDrafts = Record<string, VehicleDraft>;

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

const baselineVariants = (rows: ServiceType[]): VariantDrafts =>
  Object.fromEntries(rows.map((row) => [row.id, cleanVariants(row.variants)]));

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

const variantsDirty = (drafts: VariantDrafts, rows: ServiceType[]): boolean =>
  rows.some((row) => {
    const draft = drafts[row.id];
    if (!draft) return false;
    const original = cleanVariants(row.variants);
    return draft.length !== original.length || draft.some((name, index) => name !== original[index]);
  });

type Loaded = {
  cards: ServiceCard[];
  types: ServiceType[];
  details: Record<string, VehicleDetail>;
  options: Record<string, VehicleOption>;
  art: Record<string, { image?: string }>;
};

const loadCatalog = async (): Promise<Loaded> => {
  const [cards, types, settings] = await Promise.all([
    loadServiceCards(),
    loadServiceTypes(),
    loadSettingsBundle(),
  ]);
  return {
    cards,
    types,
    details: settings.details,
    options: settings.options,
    art: settings.art as Record<string, { image?: string }>,
  };
};

type ScopeSummary = {
  scope: ServiceScopeRow;
  count: number;
  visible: number;
};

const summarize = (
  card: ServiceCard,
  cards: ServiceCard[],
  types: ServiceType[],
  options: Record<string, VehicleOption>,
): ScopeSummary[] =>
  scopesForCard(card, cards, types).map((scope) => {
    const names = cleanVariants(scope.row.variants);
    const visible = names.filter((name) => vehicleOptionVisible(scope.row, name, options)).length;
    return { scope, count: names.length, visible };
  });

export default function ServicesPage() {
  const toast = useToast();
  const [search, setSearch] = useState('');
  const [category, setCategory] = useState('all');
  const [status, setStatus] = useState('all');
  const [busyId, setBusyId] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);

  const { data: catalog, loading, error, reload } = useAsync(loadCatalog, []);

  /** Real services only. Duplicated cards are folded out and listed apart. */
  const { rows, duplicates } = useMemo(() => {
    const split = splitCards(catalog?.cards ?? []);
    return { rows: split.cards, duplicates: split.duplicates };
  }, [catalog]);
  const allCards = useMemo(() => catalog?.cards ?? [], [catalog]);
  const types = useMemo(() => catalog?.types ?? [], [catalog]);
  const options = useMemo(() => catalog?.options ?? {}, [catalog]);
  const suggestions = useMemo(() => knownVehicleNames(types), [types]);

  const summaries = useMemo(
    () =>
      Object.fromEntries(
        rows.map((card) => [card.id, summarize(card, allCards, types, options)]),
      ) as Record<string, ScopeSummary[]>,
    [rows, allCards, types, options],
  );

  const stats = useMemo(() => {
    const scopeCount = Object.values(summaries).reduce((sum, list) => sum + list.length, 0);
    const vehicleCount = Object.values(summaries).reduce(
      (sum, list) => sum + list.reduce((total, item) => total + item.count, 0),
      0,
    );
    return {
      total: rows.length,
      active: rows.filter((row) => row.active).length,
      scopes: scopeCount,
      vehicles: vehicleCount,
    };
  }, [rows, summaries]);

  const visible = useMemo(() => {
    const q = search.trim().toLowerCase();
    return rows.filter((row) => {
      if (category !== 'all' && row.category !== category) return false;
      if (status === 'active' && !row.active) return false;
      if (status === 'hidden' && row.active) return false;
      if (!q) return true;
      return (
        row.name_ar.toLowerCase().includes(q) ||
        row.name_en.toLowerCase().includes(q) ||
        row.code.toLowerCase().includes(q)
      );
    });
  }, [rows, search, category, status]);

  const [selected, setSelected] = useState<ServiceCard | null>(null);
  const [fareDrafts, setFareDrafts] = useState<FareDrafts | null>(null);
  const [variantDrafts, setVariantDrafts] = useState<VariantDrafts | null>(null);
  const [vehicleDrafts, setVehicleDrafts] = useState<VehicleDrafts | null>(null);

  const selectedCard = useMemo(
    () => (selected ? allCards.find((row) => row.id === selected.id) ?? selected : null),
    [allCards, selected],
  );
  const ownScopes = useMemo(
    () => (selectedCard && catalog ? scopesForCard(selectedCard, allCards, types) : []),
    [selectedCard, allCards, catalog, types],
  );
  const ownRows = useMemo(() => ownScopes.map((scope) => scope.row), [ownScopes]);
  const fares = useMemo(() => fareDrafts ?? emptyFareDrafts(ownRows), [fareDrafts, ownRows]);
  const variants = useMemo(
    () => variantDrafts ?? baselineVariants(ownRows),
    [variantDrafts, ownRows],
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
          draft.visible !== (current?.visible ?? true) ||
          draft.hourlyRate !== (current?.hourly_rate ?? 0) ||
          draft.description.trim() !== description.trim()
        );
      }),
    );
  }, [catalog, ownRows, variants, vehicleDrafts]);

  const dirty =
    faresDirty(fares, ownRows) || variantsDirty(variants, ownRows) || vehiclesDirty;

  const patchFare = (row: ServiceType, change: Partial<FareDraft>) => {
    setFareDrafts((current) => {
      const base = current ?? emptyFareDrafts(ownRows);
      const rowDraft = base[row.id] ?? emptyFareDrafts([row])[row.id];
      return { ...base, [row.id]: { ...rowDraft, ...change } };
    });
  };

  const addVariant = (row: ServiceType, rawName: string) => {
    const name = rawName.trim();
    if (!name || name.includes(':')) return;
    setVariantDrafts((current) => {
      const base = current ?? baselineVariants(ownRows);
      const list = base[row.id] ?? [];
      if (list.some((item) => normalizeLabel(item) === normalizeLabel(name))) return base;
      return { ...base, [row.id]: [...list, name] };
    });
  };

  const removeVariant = (row: ServiceType, name: string) => {
    setVariantDrafts((current) => {
      const base = current ?? baselineVariants(ownRows);
      const list = base[row.id] ?? [];
      return { ...base, [row.id]: list.filter((item) => item !== name) };
    });
  };

  const patchVehicle = (row: ServiceType, name: string, change: Partial<VehicleDraft>) => {
    const key = `${row.code}:${name}`;
    setVehicleDrafts((current) => ({
      ...(current ?? {}),
      [key]: { ...vehicleDraft(row, name), ...change },
    }));
  };

  const closeDetail = () => {
    setSelected(null);
    setFareDrafts(null);
    setVariantDrafts(null);
    setVehicleDrafts(null);
  };

  const save = async () => {
    if (!selectedCard || !catalog) return;
    const sb = requireClient();
    const snapshot = catalog;
    setSaving(true);
    try {
      const { data: auth } = await sb.auth.getUser();
      const stamp = new Date().toISOString();

      const optionValue: Record<string, VehicleOption> = {};
      const detailValue: Record<string, VehicleDetail> = {};
      for (const row of ownRows) {
        for (const name of variants[row.id] ?? []) {
          const key = `${row.code}:${name}`;
          const draft = vehicleDraft(row, name);
          optionValue[key] = { visible: draft.visible, hourly_rate: draft.hourlyRate };
          const original = snapshot.details[key]?.description ?? '';
          if (draft.description.trim() !== original.trim()) {
            detailValue[key] = {
              ...(snapshot.details[key] ?? {}),
              description: draft.description.trim(),
            };
          }
        }
      }

      // The booking screen reads `ride:<key>` (scooter, private, tricycle, van,
      // bus). Mirror the inside/outside-city vehicles onto those keys so a
      // change here reaches the booking screen as well as the rider home.
      const rideNow = new Map<string, { visible: boolean; hourly: number; description: string }>();
      for (const row of ownRows) {
        if (!isRideScopeCode(row.code)) continue;
        for (const name of variants[row.id] ?? []) {
          const rideKey = rideKeyForName(name);
          if (!rideKey) continue;
          const draft = vehicleDraft(row, name);
          const prev = rideNow.get(rideKey);
          rideNow.set(rideKey, {
            visible: (prev?.visible ?? false) || draft.visible,
            hourly: prev && prev.hourly > 0 ? prev.hourly : draft.hourlyRate,
            description: draft.description.trim() || prev?.description || '',
          });
        }
      }
      for (const [rideKey, info] of rideNow) {
        const key = `ride:${rideKey}`;
        optionValue[key] = { visible: info.visible, hourly_rate: info.hourly };
        if (info.description && info.description !== (snapshot.details[key]?.description ?? '').trim()) {
          detailValue[key] = { ...(snapshot.details[key] ?? {}), description: info.description };
        }
      }
      // A vehicle removed from both ride scopes must disappear from the
      // booking screen too, without losing its saved rate.
      for (const row of ownRows) {
        if (!isRideScopeCode(row.code)) continue;
        for (const name of cleanVariants(row.variants)) {
          const rideKey = rideKeyForName(name);
          if (!rideKey || rideNow.has(rideKey)) continue;
          const key = `ride:${rideKey}`;
          optionValue[key] = {
            visible: false,
            hourly_rate: snapshot.options[key]?.hourly_rate ?? 0,
          };
        }
      }

      const { error: optionError } = await sb.from('app_settings').upsert({
        key: 'vehicle_options',
        value: { ...snapshot.options, ...optionValue },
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
      for (const row of ownRows) {
        const draft = fares[row.id] ?? emptyFareDrafts([row])[row.id];
        const numbers = {
          base_fare: Number(draft.base_fare),
          per_km: Number(draft.per_km),
          per_min: Number(draft.per_min),
          min_fare: Number(draft.min_fare),
          hourly_rate: Number(draft.hourly_rate),
        };
        if (Object.values(numbers).some((value) => !Number.isFinite(value) || value < 0)) {
          toast.error(`قيمة غير صحيحة في «${row.name}» — كل الأسعار أرقام موجبة.`);
          return;
        }
        const nextVariants = variants[row.id] ?? [];
        const originalVariants = cleanVariants(row.variants);
        const variantsChanged =
          nextVariants.length !== originalVariants.length ||
          nextVariants.some((name, index) => name !== originalVariants[index]);
        const changed =
          numbers.base_fare !== Number(row.base_fare ?? 0) ||
          numbers.per_km !== Number(row.per_km ?? 0) ||
          numbers.per_min !== Number(row.per_min ?? 0) ||
          numbers.min_fare !== Number(row.min_fare ?? 0) ||
          numbers.hourly_rate !== Number(row.hourly_rate ?? 0) ||
          draft.active !== row.active ||
          variantsChanged;
        if (!changed) continue;
        const payload = variantsChanged
          ? { ...numbers, active: draft.active, variants: nextVariants, updated_at: stamp }
          : { ...numbers, active: draft.active, updated_at: stamp };
        const { error: fareError } = await sb
          .from('service_types')
          .update(payload)
          .eq('id', row.id);
        if (fareError) throw new Error(fareError.message);
      }

      await reload();
      toast.success(`تم حفظ «${selectedCard.name_ar}» ونطاقاتها ومركباتها`);
      closeDetail();
    } catch (err) {
      toast.error(err instanceof Error ? err.message : 'تعذّر الحفظ');
    } finally {
      setSaving(false);
    }
  };

  const toggleActive = async (row: ServiceCard) => {
    const sb = requireClient();
    setBusyId(row.id);
    const next = !row.active;
    const { error: updateError } = await sb
      .from('services')
      .update({ active: next, updated_at: new Date().toISOString() })
      .eq('id', row.id);
    setBusyId(null);
    if (updateError) {
      toast.error(`تعذّر تحديث «${row.name_ar}»: ${updateError.message}`);
      return;
    }
    reload();
    if (selected?.id === row.id) setSelected((current) => (current ? { ...current, active: next } : current));
    toast.success(next ? `تم تفعيل «${row.name_ar}»` : `تم إخفاء «${row.name_ar}» من التطبيق`);
  };

  const remove = async (row: ServiceCard) => {
    const sb = requireClient();
    const { error: deleteError } = await sb.from('services').delete().eq('id', row.id);
    if (deleteError) {
      toast.error(`تعذّر حذف «${row.name_ar}»: ${deleteError.message}`);
      return;
    }
    reload();
    if (selected?.id === row.id) closeDetail();
    toast.success(`تم حذف «${row.name_ar}»`);
  };

  return (
    <>
      <PageHeader
        title="الخدمات"
        subtitle="كل خدمة لها نطاقاتها: داخل المدينة وخارج المدينة. لكل نطاق سعره ومركباته التي يحددها الأدمن."
        actions={
          <>
            <Link href="/services/edit" className={btnCls}>
              + إضافة خدمة
            </Link>
            <Link href="/service-art" className={ghostCls}>
              صور الخدمات
            </Link>
            <button type="button" className={ghostCls} onClick={reload}>
              تحديث
            </button>
          </>
        }
      />

      {error ? <div className="mb-4"><ErrorState message={error} onRetry={reload} /></div> : null}

      <div className="mb-4 grid grid-cols-2 gap-3 lg:grid-cols-4">
        <StatTile label="إجمالي الخدمات" value={stats.total} hint="خدمات مستقلة في القائمة" tone="brand" />
        <StatTile label="خدمات ظاهرة" value={stats.active} hint="يراها الراكب الآن" tone="ok" />
        <StatTile label="نطاقات التسعير" value={stats.scopes} hint="داخل وخارج المدينة لكل خدمة" tone="info" />
        <StatTile label="مركبات مُدارة" value={stats.vehicles} hint="على مستوى كل نطاق" tone="warn" />
      </div>

      {duplicates.length > 0 ? (
        <div className="mb-4">
          <Panel
            title="بطاقات مكررة"
            description="بطاقات خدمات لها نفس كود خدمة أخرى. احذفها حتى لا تظهر الخدمة مرتين."
          >
            <div className="flex flex-col gap-2">
              {duplicates.map((dup) => (
                <div
                  key={dup.id}
                  className="flex flex-wrap items-center justify-between gap-2 rounded-xl border border-warn/40 bg-warn/10 px-3 py-2"
                >
                  <div>
                    <div className="text-sm font-semibold text-ink">{dup.name_ar}</div>
                    <div className="text-[11px] text-muted">
                      {dup.name_en} · <span className="font-mono">{dup.code}</span> — مكررة لخدمة «
                      {allCards.find((row) => row.code === CARD_ALIASES[dup.code])?.name_ar ?? 'خدمة أخرى'}»
                    </div>
                  </div>
                  <ConfirmButton
                    label="حذف البطاقة المكررة"
                    title={`حذف «${dup.name_ar}»`}
                    message="البطاقة المكررة غير مستخدمة في أي تسعير أو مركبة. سيُحذف صفها من جدول services."
                    onConfirm={() => remove(dup)}
                  />
                </div>
              ))}
            </div>
          </Panel>
        </div>
      ) : null}

      <Panel
        title="قائمة الخدمات"
        description={`${visible.length} من ${rows.length} خدمة — الخدمات والمركبات في قائمة واحدة`}
        actions={
          <div className="flex flex-wrap items-end gap-2">
            <Field label="بحث" className="w-52">
              <input
                className={inputCls}
                placeholder="بالاسم العربي أو الإنجليزي"
                value={search}
                onChange={(event) => setSearch(event.target.value)}
              />
            </Field>
            <Field label="التصنيف" className="w-36">
              <select className={inputCls} value={category} onChange={(event) => setCategory(event.target.value)}>
                <option value="all">كل التصنيفات</option>
                {CATEGORY_OPTIONS.map((option) => (
                  <option key={option.value} value={option.value}>
                    {option.label}
                  </option>
                ))}
              </select>
            </Field>
          </div>
        }
      >
        <Tabs
          active={category}
          onChange={setCategory}
          items={[
            { id: 'all', label: 'كل التصنيفات' },
            ...CATEGORY_OPTIONS.map((option) => ({ id: option.value, label: option.label })),
          ]}
        />
        <Tabs
          active={status}
          onChange={setStatus}
          items={[
            { id: 'all', label: 'الكل', count: rows.length },
            { id: 'active', label: 'ظاهرة', count: rows.filter((row) => row.active).length },
            { id: 'hidden', label: 'مخفية', count: rows.filter((row) => !row.active).length },
          ]}
        />

        {loading ? (
          <SkeletonTable rows={4} cols={4} />
        ) : visible.length === 0 ? (
          <EmptyState
            title={rows.length === 0 ? 'لا توجد خدمات بعد' : 'لا نتائج مطابقة'}
            message={rows.length === 0 ? 'ابدأ بإضافة أول خدمة لتظهر في التطبيق.' : 'جرّب تعديل البحث أو التصنيف.'}
            action={
              rows.length === 0 ? (
                <Link href="/services/edit" className={btnCls}>
                  + إضافة خدمة
                </Link>
              ) : (
                <button
                  type="button"
                  className={ghostCls}
                  onClick={() => {
                    setSearch('');
                    setCategory('all');
                    setStatus('all');
                  }}
                >
                  مسح المرشّحات
                </button>
              )
            }
          />
        ) : (
          <div className="svc-grid">
            {visible.map((row) => {
              const scopes = summaries[row.id] ?? [];
              return (
                <article key={row.id} className={cx('svc-card', !row.active && 'is-hidden')}>
                  <div className="flex items-start gap-3">
                    <span
                      className="svc-card-icon"
                      style={{ backgroundColor: `${row.color_theme}1f`, color: row.color_theme }}
                      aria-hidden
                    >
                      {row.icon.length <= 2 ? row.icon : '🧩'}
                    </span>
                    <div className="min-w-0 flex-1">
                      <div className="flex flex-wrap items-center gap-1.5">
                        <h3 className="m-0 text-[15px] font-bold text-ink">{row.name_ar}</h3>
                        <span className="font-mono text-[10px] text-muted">{row.code}</span>
                      </div>
                      <div className="text-[11px] text-muted">{row.name_en}</div>
                    </div>
                    <button
                      type="button"
                      role="switch"
                      aria-checked={row.active}
                      aria-label={`${row.active ? 'إخفاء' : 'إظهار'} ${row.name_ar}`}
                      disabled={busyId === row.id}
                      onClick={() => void toggleActive(row)}
                      className={cx(
                        'svc-switch',
                        row.active ? 'is-on' : 'is-off',
                      )}
                    >
                      <span className="svc-switch-knob" />
                    </button>
                  </div>

                  <p className="svc-card-desc">
                    {row.description || 'خدمة في كتالوج توصّلني.'}
                  </p>

                  <div className="flex flex-wrap gap-1.5">
                    <Badge tone="info">{labelOf(CATEGORY_OPTIONS, row.category)}</Badge>
                    <Badge tone="neutral">{labelOf(PRICING_OPTIONS, row.pricing_model)}</Badge>
                    <Badge tone={row.active ? 'ok' : 'warn'}>{row.active ? 'ظاهرة في التطبيق' : 'مخفية'}</Badge>
                  </div>

                  <div className="svc-card-scopes">
                    {scopes.length === 0 ? (
                      <div className="svc-card-empty">لا توجد نطاقات تسعير لهذه الخدمة</div>
                    ) : (
                      scopes.map(({ scope, count, visible: shown }) => (
                        <div key={scope.row.id} className="svc-card-scope">
                          <span className="svc-card-scope-icon" aria-hidden>
                            {scope.scope.icon}
                          </span>
                          <div className="min-w-0 flex-1">
                            <div className="flex flex-wrap items-center gap-1.5">
                              <span className="text-[12.5px] font-semibold text-ink">{scope.scope.label}</span>
                              {scope.sharedWith ? (
                                <span className="svc-shared-tag">مشترك مع {scope.sharedWith.name_ar}</span>
                              ) : null}
                            </div>
                            <div className="text-[10.5px] text-muted">
                              {scope.row.name} · {scope.row.active ? 'النطاق مفعّل' : 'النطاق مخفي'}
                            </div>
                          </div>
                          <span className="svc-count" title={`${shown} من ${count} مركبة ظاهرة`}>
                            {shown}/{count} مركبة
                          </span>
                        </div>
                      ))
                    )}
                  </div>

                  <div className="svc-card-actions">
                    <button
                      type="button"
                      className={btnCls}
                      aria-label={`تفاصيل ${row.name_ar}`}
                      onClick={() => setSelected(row)}
                    >
                      إدارة النطاقات والمركبات
                    </button>
                    <Link href={`/services/edit?id=${row.id}`} className={ghostCls}>
                      تعديل
                    </Link>
                    <ConfirmButton
                      label="حذف"
                      title={`حذف «${row.name_ar}»`}
                      message="سيُحذف صف الخدمة نهائيًا. إن كانت مستخدمة سابقًا فالأفضل إخفاؤها بدل الحذف."
                      onConfirm={() => remove(row)}
                    />
                  </div>
                </article>
              );
            })}
          </div>
        )}
      </Panel>

      <Modal
        open={selected !== null}
        title={selected ? `تفاصيل: ${selected.name_ar}` : 'تفاصيل الخدمة'}
        onClose={closeDetail}
        width="max-w-5xl"
      >
        {selectedCard && catalog ? (
          <ServiceDetailsPanel
            card={selectedCard}
            scopes={ownScopes}
            fareDrafts={fares}
            onPatchFare={patchFare}
            variantDrafts={variants}
            onAddVariant={addVariant}
            onRemoveVariant={removeVariant}
            vehicleDraft={vehicleDraft}
            onPatchVehicle={patchVehicle}
            vehicleImage={(row, name) => catalog.art[`${row.code}:${name}`]?.image ?? null}
            suggestions={suggestions}
            onSave={save}
            busy={saving}
            dirty={dirty}
          />
        ) : (
          <SkeletonTable rows={6} cols={4} />
        )}
      </Modal>
    </>
  );
}

function StatTile({
  label,
  value,
  hint,
  tone,
}: {
  label: string;
  value: number;
  hint: string;
  tone: 'brand' | 'ok' | 'info' | 'warn';
}) {
  return (
    <div className={cx('svc-stat', `tone-${tone}`)}>
      <div className="text-[11.5px] font-semibold text-muted">{label}</div>
      <div className="svc-stat-value">{value}</div>
      <div className="text-[10.5px] text-muted">{hint}</div>
    </div>
  );
}
