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
  tableCls,
  tdCls,
  thCls,
} from '@/components/kit';
import { ServiceDetailsPanel, type FareDraft, type VehicleDraft } from '@/components/service-details';
import { useToast } from '@/components/toast';
import { ConfirmButton } from '@/components/confirm';
import { CATEGORY_OPTIONS, PRICING_OPTIONS, PROVIDER_OPTIONS, labelOf } from '@/lib/constants';
import {
  allVehicles,
  loadServiceCards,
  loadServiceTypes,
  loadSettingsBundle,
  splitCards,
  typesForCard,
  type ServiceCard,
  type ServiceType,
  type Vehicle,
  type VehicleDetail,
  type VehicleOption,
} from '@/lib/catalogue';
import { requireClient } from '@/lib/settings';
import { useAsync } from '@/lib/use-async';

type Drafts = Record<string, VehicleDraft>;

const emptyDrafts = (vehicles: Vehicle[]): Drafts =>
  Object.fromEntries(
    vehicles.map((vehicle) => [
      vehicle.key,
      {
        description: '',
        visible: vehicle.visible,
        hourlyRate: vehicle.hourlyRate ?? 0,
      },
    ]),
  );

const dirtyFor = (drafts: Drafts, vehicles: Vehicle[]): boolean =>
  vehicles.some((vehicle) => {
    const draft = drafts[vehicle.key];
    if (!draft) return false;
    return (
      draft.description !== '' ||
      draft.visible !== vehicle.visible ||
      draft.hourlyRate !== (vehicle.hourlyRate ?? 0)
    );
  });

type FareDrafts = Record<string, FareDraft>;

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

type Loaded = {
  cards: ServiceCard[];
  types: ServiceType[];
  details: Record<string, VehicleDetail>;
  options: Record<string, VehicleOption>;
};

const loadCatalog = async (): Promise<Loaded> => {
  const [cards, types, settings] = await Promise.all([
    loadServiceCards(),
    loadServiceTypes(),
    loadSettingsBundle(),
  ]);
  return { cards, types, details: settings.details, options: settings.options };
};

export default function ServicesPage() {
  const toast = useToast();
  const [search, setSearch] = useState('');
  const [category, setCategory] = useState('all');
  const [status, setStatus] = useState('all');
  const [busyId, setBusyId] = useState<string | null>(null);

  const { data: catalog, loading, error, reload } = useAsync(loadCatalog, []);

  /** Real services only. Duplicated cards are folded out and listed apart. */
  const { rows, duplicates } = useMemo(() => {
    const split = splitCards(catalog?.cards ?? []);
    return { rows: split.cards, duplicates: split.duplicates };
  }, [catalog]);
  const allCards = useMemo(() => catalog?.cards ?? [], [catalog]);
  const types = useMemo(() => catalog?.types ?? [], [catalog]);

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
  const [drafts, setDrafts] = useState<Drafts | null>(null);
  const [fareDrafts, setFareDrafts] = useState<FareDrafts | null>(null);
  const [dirty, setDirty] = useState(false);

  const selectedCard = useMemo(
    () => (selected ? allCards.find((row) => row.id === selected.id) ?? selected : null),
    [allCards, selected],
  );
  const ownTypes = useMemo(
    () => (selectedCard && catalog ? typesForCard(selectedCard, allCards, types) : []),
    [selectedCard, allCards, catalog, types],
  );
  const vehicles = useMemo(() => {
    if (!catalog || ownTypes.length === 0) return [];
    return allVehicles(ownTypes, { details: catalog.details, art: {}, options: catalog.options });
  }, [catalog, ownTypes]);

  const typeOf = ownTypes[0] ?? null;

  const patchVehicle = (vehicle: Vehicle, change: Partial<VehicleDraft>) => {
    setDrafts((current) => {
      const base = current?.[vehicle.key] ?? {
        description: vehicle.description,
        visible: vehicle.visible,
        hourlyRate: vehicle.hourlyRate ?? 0,
      };
      return { ...(current ?? {}), [vehicle.key]: { ...base, ...change } };
    });
    setDirty(true);
  };

  const patchFare = (row: ServiceType, change: Partial<FareDraft>) => {
    setFareDrafts((current) => {
      const base = current?.[row.id] ?? emptyFareDrafts([row])[row.id];
      return { ...(current ?? {}), [row.id]: { ...base, ...change } };
    });
    setDirty(true);
  };

  const save = async () => {
    if (!selected || !drafts || !catalog) return;
    const sb = requireClient();
    const snapshot = catalog;
    const fares = fareDrafts ?? emptyFareDrafts(ownTypes);
    try {
      const { data: auth } = await sb.auth.getUser();
      const stamp = new Date().toISOString();

      const optionValue: Record<string, VehicleOption> = {};
      const detailValue: Record<string, VehicleDetail> = {};
      for (const vehicle of vehicles) {
        const draft = drafts[vehicle.key];
        if (!draft) continue;
        optionValue[vehicle.key] = {
          visible: draft.visible,
          hourly_rate: draft.hourlyRate,
        };
        if (draft.description !== '') {
          detailValue[vehicle.key] = {
            ...(snapshot.details[vehicle.key] ?? {}),
            description: draft.description,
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

      // Only the fare rows that changed are written back to service_types.
      for (const row of ownTypes) {
        const draft = fares[row.id];
        if (!draft) continue;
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
        const changed =
          numbers.base_fare !== Number(row.base_fare ?? 0) ||
          numbers.per_km !== Number(row.per_km ?? 0) ||
          numbers.per_min !== Number(row.per_min ?? 0) ||
          numbers.min_fare !== Number(row.min_fare ?? 0) ||
          numbers.hourly_rate !== Number(row.hourly_rate ?? 0) ||
          draft.active !== row.active;
        if (!changed) continue;
        const { error: fareError } = await sb
          .from('service_types')
          .update({ ...numbers, active: draft.active, updated_at: stamp })
          .eq('id', row.id);
        if (fareError) throw new Error(fareError.message);
      }

      await reload();
      toast.success(`تم حفظ «${selected.name_ar}» وفئات تسعيرها ومركباتها`);
      setSelected(null);
      setDrafts(null);
      setFareDrafts(null);
      setDirty(false);
    } catch (err) {
      toast.error(err instanceof Error ? err.message : 'تعذّر الحفظ');
    } finally {
      setBusyId(null);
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
    if (selected?.id === row.id) {
      setSelected(null);
      setDrafts(null);
      setFareDrafts(null);
      setDirty(false);
    }
    toast.success(`تم حذف «${row.name_ar}»`);
  };

  const openDetail = (row: ServiceCard) => {
    setSelected(row);
    setDrafts(null);
    setFareDrafts(null);
    setDirty(false);
  };

  const closeDetail = () => {
    setSelected(null);
    setDrafts(null);
    setFareDrafts(null);
    setDirty(false);
  };

  return (
    <>
      <PageHeader
        title="الخدمات"
        subtitle="الخدمات الرسمية فقط في مكان واحد. فئات التسعير والمركبات تظهر داخل خدمتها ولا تُعرض كخدمات منفصلة."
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

      {duplicates.length > 0 ? (
        <div className="mb-4">
          <Panel
            title="بطاقات مكررة"
            description="بطاقات خدمات لها نفس معنى خدمة أخرى ولا ترتبط بأي فئة تسعير أو مركبة. احذفها حتى لا تظهر الخدمة مرتين."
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
                      {rows.find((row) => row.code === 'ship')?.name_ar ?? 'الشحن والطرود'}»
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
          <SkeletonTable rows={5} cols={6} />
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
          <>
            <div className="hidden md:block">
              <table className={tableCls}>
                <thead>
                  <tr className="border-b border-line">
                    <th className={thCls}>الخدمة</th>
                    <th className={thCls}>الكود</th>
                    <th className={thCls}>التصنيف</th>
                    <th className={thCls}>التسعير</th>
                    <th className={thCls}>فئات التسعير</th>
                    <th className={thCls}>المركبات</th>
                    <th className={thCls}>الحالة</th>
                    <th className={thCls}>إجراءات</th>
                  </tr>
                </thead>
                <tbody>
                  {visible.map((row) => (
                    <tr key={row.id} className="border-b border-line/60">
                      <td className={tdCls}>
                        <div className="flex items-center gap-2">
                          <span
                            className="grid h-8 w-8 place-items-center rounded-lg text-sm"
                            style={{ backgroundColor: `${row.color_theme}22`, color: row.color_theme }}
                            aria-hidden
                          >
                            {row.icon.length <= 2 ? row.icon : '🧩'}
                          </span>
                          <div>
                            <div className="font-semibold">{row.name_ar}</div>
                            <div className="text-[11px] text-muted">{row.name_en}</div>
                          </div>
                        </div>
                      </td>
                      <td className={cx(tdCls, 'font-mono text-[11px] text-muted')}>{row.code}</td>
                      <td className={tdCls}>{labelOf(CATEGORY_OPTIONS, row.category)}</td>
                      <td className={tdCls}>{labelOf(PRICING_OPTIONS, row.pricing_model)}</td>
                      <td className={tdCls}>
                        <TypeCount card={row} cards={allCards} types={types} />
                      </td>
                      <td className={tdCls}>
                        <VehicleCount
                          card={row}
                          cards={allCards}
                          types={types}
                          details={catalog?.details ?? {}}
                          options={catalog?.options ?? {}}
                        />
                      </td>
                      <td className={tdCls}>
                        <button
                          type="button"
                          role="switch"
                          aria-checked={row.active}
                          aria-label={`${row.active ? 'إخفاء' : 'إظهار'} ${row.name_ar}`}
                          disabled={busyId === row.id}
                          onClick={() => void toggleActive(row)}
                          className={cx(
                            'h-5 w-9 rounded-full border transition',
                            row.active ? 'border-ok bg-ok/70' : 'border-line bg-[#0d1626]',
                          )}
                        >
                          <span
                            className={cx('block h-4 w-4 rounded-full bg-white', row.active ? 'mr-0.5' : 'mr-[18px]')}
                          />
                        </button>
                      </td>
                      <td className={tdCls}>
                        <div className="flex items-center gap-1.5">
                          <button
                            type="button"
                            className={ghostCls}
                            aria-label={`تفاصيل ${row.name_ar}`}
                            onClick={() => openDetail(row)}
                          >
                            تفاصيل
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
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>

            <div className="flex flex-col gap-2 md:hidden">
              {visible.map((row) => (
                <article key={row.id} className="rounded-xl border border-line bg-surface2/60 p-3">
                  <div className="flex items-start justify-between gap-2">
                    <div>
                      <div className="font-semibold text-ink">{row.name_ar}</div>
                      <div className="text-[11px] text-muted">{row.name_en}</div>
                    </div>
                    <Badge tone={row.active ? 'ok' : 'warn'}>{row.active ? 'ظاهرة' : 'مخفية'}</Badge>
                  </div>
                  <dl className="mt-2 grid grid-cols-2 gap-1 text-[11.5px] text-muted">
                    <div>التصنيف: {labelOf(CATEGORY_OPTIONS, row.category)}</div>
                    <div>التسعير: {labelOf(PRICING_OPTIONS, row.pricing_model)}</div>
                    <div>المقدّم: {labelOf(PROVIDER_OPTIONS, row.provider_type)}</div>
                    <div>الترتيب: {row.sort_order}</div>
                  </dl>
                  <div className="mt-3 flex flex-wrap gap-1.5">
                    <button type="button" className={ghostCls} onClick={() => openDetail(row)}>
                      تفاصيل الخدمة
                    </button>
                    <Link href={`/services/edit?id=${row.id}`} className={ghostCls}>
                      تعديل
                    </Link>
                    <button type="button" className={ghostCls} onClick={() => void toggleActive(row)}>
                      {row.active ? 'إخفاء' : 'إظهار'}
                    </button>
                  </div>
                </article>
              ))}
            </div>
          </>
        )}
      </Panel>

      <Modal
        open={selected !== null}
        title={selected ? `تفاصيل: ${selected.name_ar}` : 'تفاصيل الخدمة'}
        onClose={closeDetail}
        width="max-w-4xl"
      >
        {selectedCard && catalog ? (
          <ServiceDetailsPanel
            card={selectedCard}
            type={typeOf}
            types={ownTypes}
            fareDrafts={fareDrafts ?? emptyFareDrafts(ownTypes)}
            onPatchFare={patchFare}
            vehicles={vehicles}
            drafts={drafts ?? emptyDrafts(vehicles)}
            onToggleVehicle={(vehicle) =>
              patchVehicle(vehicle, { visible: !(drafts?.[vehicle.key]?.visible ?? vehicle.visible) })
            }
            onPatchDescription={(vehicle, value) => patchVehicle(vehicle, { description: value })}
            onSetRate={(vehicle, rate) => patchVehicle(vehicle, { hourlyRate: rate })}
            onSave={save}
            busy={busyId === 'detail'}
            dirty={
              dirty ||
              dirtyFor(drafts ?? {}, vehicles) ||
              faresDirty(fareDrafts ?? emptyFareDrafts(ownTypes), ownTypes)
            }
          />
        ) : (
          <SkeletonTable rows={6} cols={4} />
        )}
      </Modal>
    </>
  );
}

/** The fare rows a service owns, shown as a compact count. */
function TypeCount({ card, cards, types }: { card: ServiceCard; cards: ServiceCard[]; types: ServiceType[] }) {
  const count = typesForCard(card, cards, types).length;
  return <span className="text-[12px] text-muted">{count}</span>;
}

/** The vehicles a service lists, shown as a compact count. */
function VehicleCount({
  card,
  cards,
  types,
  details,
  options,
}: {
  card: ServiceCard;
  cards: ServiceCard[];
  types: ServiceType[];
  details: Record<string, VehicleDetail>;
  options: Record<string, VehicleOption>;
}) {
  const count = useMemo(() => {
    const own = typesForCard(card, cards, types);
    if (own.length === 0) return 0;
    return new Set(allVehicles(own, { details, art: {}, options }).map((vehicle) => vehicle.key)).size;
  }, [card, cards, types, details, options]);
  return <span className="text-[12px] text-muted">{count}</span>;
}
