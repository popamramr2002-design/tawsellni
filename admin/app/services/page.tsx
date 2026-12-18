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
import { ServiceDetailsPanel, type VehicleDraft } from '@/components/service-details';
import { useToast } from '@/components/toast';
import { ConfirmButton } from '@/components/confirm';
import { CATEGORY_OPTIONS, PRICING_OPTIONS, PROVIDER_OPTIONS, labelOf } from '@/lib/constants';
import {
  allVehicles,
  loadServiceCards,
  loadServiceTypes,
  loadSettingsBundle,
  type ServiceCard,
  type ServiceType,
  type Vehicle,
  type VehicleDetail,
  type VehicleOption,
} from '@/lib/catalogue';
import { requireClient } from '@/lib/settings';
import { useAsync } from '@/lib/use-async';

type ServiceRow = ServiceCard;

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

type Loaded = {
  cards: ServiceRow[];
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

/** The `service_types` rows that belong to a service card. */
const servicesFor = (row: ServiceRow, types: ServiceType[]): ServiceType[] => {
  const own = types.filter((type) => type.code === row.code);
  if (own.length > 0) return own;
  if (row.code === 'scooter') {
    // The ride screen offers the motorbike through the `ride` row.
    return types.filter((type) => type.code === 'ride');
  }
  return [];
};

export default function ServicesPage() {
  const toast = useToast();
  const [search, setSearch] = useState('');
  const [category, setCategory] = useState('all');
  const [status, setStatus] = useState('all');
  const [busyId, setBusyId] = useState<string | null>(null);

  const { data: catalog, loading, error, reload } = useAsync(loadCatalog, []);

  const rows = useMemo(() => catalog?.cards ?? [], [catalog]);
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

  const [selected, setSelected] = useState<ServiceRow | null>(null);
  const [drafts, setDrafts] = useState<Drafts | null>(null);
  const [dirty, setDirty] = useState(false);

  const vehicles = useMemo(() => {
    if (!catalog || !selected) return [];
    const own = servicesFor(selected, types);
    if (own.length === 0) return [];
    return allVehicles(own, { details: catalog.details, art: {}, options: catalog.options });
  }, [catalog, selected, types]);

  const cardOf = catalog?.cards.find((row) => row.id === selected?.id) ?? null;
  const typeOf = selected ? servicesFor(selected, types)[0] ?? null : null;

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

  const save = async () => {
    if (!selected || !drafts || !catalog) return;
    const sb = requireClient();
    const snapshot = catalog;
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

      await reload();
      toast.success(`تم حفظ «${selected.name_ar}» ومركباتها`);
      setSelected(null);
      setDrafts(null);
      setDirty(false);
    } catch (err) {
      toast.error(err instanceof Error ? err.message : 'تعذّر الحفظ');
    } finally {
      setBusyId(null);
    }
  };

  const toggleActive = async (row: ServiceRow) => {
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

  const remove = async (row: ServiceRow) => {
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
      setDirty(false);
    }
    toast.success(`تم حذف «${row.name_ar}»`);
  };

  const openDetail = (row: ServiceRow) => {
    setSelected(row);
    setDrafts(null);
    setDirty(false);
  };

  const closeDetail = () => {
    setSelected(null);
    setDrafts(null);
    setDirty(false);
  };

  return (
    <>
      <PageHeader
        title="الخدمات"
        subtitle="كل ما يخص الخدمة في مكان واحد: بطاقتها، مركباتها، إتاحتها ونموذج التسعير. اضغط «تفاصيل» لفتح كل العناصر التابعة لها."
        actions={
          <>
            <Link href="/services/edit" className={btnCls}>
              + إضافة خدمة
            </Link>
            <button type="button" className={ghostCls} onClick={reload}>
              تحديث
            </button>
          </>
        }
      />

      {error ? <div className="mb-4"><ErrorState message={error} onRetry={reload} /></div> : null}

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
                    <th className={thCls}>المركبات</th>
                    <th className={thCls}>الترتيب</th>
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
                        <VehicleCount
                          code={row.code}
                          types={types}
                          details={catalog?.details ?? {}}
                          options={catalog?.options ?? {}}
                        />
                      </td>
                      <td className={tdCls}>{row.sort_order}</td>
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
                            className={cx('block h-3.5 w-3.5 rounded-full bg-white', row.active ? 'mr-0.5' : 'mr-[18px]')}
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
        {selected && catalog ? (
          <ServiceDetailsPanel
            card={cardOf}
            type={typeOf}
            vehicles={vehicles}
            drafts={drafts ?? emptyDrafts(vehicles)}
            onToggleVehicle={(vehicle) =>
              patchVehicle(vehicle, { visible: !(drafts?.[vehicle.key]?.visible ?? vehicle.visible) })
            }
            onPatchDescription={(vehicle, value) => patchVehicle(vehicle, { description: value })}
            onSetRate={(vehicle, rate) => patchVehicle(vehicle, { hourlyRate: rate })}
            onSave={save}
            busy={busyId === 'detail'}
            dirty={dirty}
          />
        ) : (
          <SkeletonTable rows={6} cols={4} />
        )}
      </Modal>
    </>
  );
}

/** The vehicles a service lists, shown as a compact count. */
function VehicleCount({
  code,
  types,
  details,
  options,
}: {
  code: string;
  types: ServiceType[];
  details: Record<string, VehicleDetail>;
  options: Record<string, VehicleOption>;
}) {
  const count = useMemo(() => {
    const own = types.filter((type) => type.code === code);
    const scoped = own.length > 0 ? own : code === 'scooter' ? types.filter((type) => type.code === 'ride') : [];
    if (scoped.length === 0) return 0;
    return new Set(allVehicles(scoped, { details, art: {}, options }).map((vehicle) => vehicle.key)).size;
  }, [code, types, details, options]);
  return <span className="text-[12px] text-muted">{count}</span>;
}
