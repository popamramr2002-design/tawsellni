'use client';

import Link from 'next/link';
import { useMemo, useState } from 'react';
import {
  Badge,
  EmptyState,
  ErrorState,
  Field,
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
import { ConfirmButton } from '@/components/confirm';
import { useToast } from '@/components/toast';
import {
  allVehicles,
  cleanVariants,
  isRideScopeCode,
  loadServiceCards,
  loadServiceTypes,
  loadSettingsBundle,
  rideKeyForName,
  scopesForCard,
  splitCards,
  vehicleScopeOptions,
  type ServiceCard,
  type ServiceType,
  type Vehicle,
  type VehicleOption,
} from '@/lib/catalogue';
import { readSetting, requireClient, writeSetting } from '@/lib/settings';
import { useAsync } from '@/lib/use-async';

type Loaded = {
  vehicles: Vehicle[];
  cards: ServiceCard[];
  types: ServiceType[];
  scopeLabels: Record<string, string>;
  groups: { code: string; label: string; rows: string[] }[];
};

const loadVehicles = async (): Promise<Loaded> => {
  const [cards, types, settings] = await Promise.all([
    loadServiceCards(),
    loadServiceTypes(),
    loadSettingsBundle(),
  ]);
  const options = vehicleScopeOptions(cards, types);
  const scopeLabels = Object.fromEntries(options.map((option) => [option.code, option.label]));
  const { cards: canonical } = splitCards(cards);
  const groups = canonical
    .map((card) => ({
      code: card.code,
      label: card.name_ar,
      rows: scopesForCard(card, cards, types).map((scope) => scope.row.code),
    }))
    .filter((group) => group.rows.length > 0);
  return {
    vehicles: allVehicles(types, settings, cards),
    cards,
    types,
    scopeLabels,
    groups,
  };
};

export default function VehiclesPage() {
  const toast = useToast();
  const [search, setSearch] = useState('');
  const [scope, setScope] = useState('all');
  const [busy, setBusy] = useState<string | null>(null);
  const { data, loading, error, reload } = useAsync(loadVehicles, []);

  const vehicles = useMemo(() => data?.vehicles ?? [], [data]);
  const groups = useMemo(() => data?.groups ?? [], [data]);
  const scopeLabels = useMemo(() => data?.scopeLabels ?? {}, [data]);
  const scopeCodes = useMemo(() => new Set(Object.keys(scopeLabels)), [scopeLabels]);

  const labelOfRow = (service: { code: string; name: string }) =>
    scopeLabels[service.code] ?? service.name;

  const visible = useMemo(() => {
    const q = search.trim();
    const group = groups.find((item) => item.code === scope);
    return vehicles.filter((vehicle) => {
      if (group && !vehicle.services.some((service) => group.rows.includes(service.code))) return false;
      if (!q) return true;
      return vehicle.name.includes(q) || vehicle.description.includes(q);
    });
  }, [vehicles, groups, scope, search]);

  const editHref = (vehicle: Vehicle): string => {
    const ambiguous = vehicles.filter((item) => item.name === vehicle.name).length > 1;
    const param = ambiguous ? 'key' : 'name';
    const value = ambiguous ? vehicle.key : vehicle.name;
    return `/vehicles/edit?${param}=${encodeURIComponent(value)}`;
  };

  const remove = async (vehicle: Vehicle) => {
    const sb = requireClient();
    setBusy(vehicle.key);
    try {
      const { data: rows, error: readError } = await sb
        .from('service_types')
        .select('id, code, variants');
      if (readError) throw new Error(readError.message);
      const currentOptions = await readSetting<Record<string, VehicleOption>>('vehicle_options', {});
      const optionPatch: Record<string, VehicleOption> = {};
      const strippedKeys: string[] = [];

      for (const row of (rows ?? []) as { id: string; code: string; variants: string[] | null }[]) {
        if (!scopeCodes.has(row.code)) continue;
        const variants = row.variants ?? [];
        if (!variants.some((name) => name.trim() === vehicle.name)) continue;

        if (isRideScopeCode(row.code)) {
          // Ride vehicles are hidden, not removed: the booking screen reads
          // the fixed `ride:<key>` entry for each one.
          const rideKey = rideKeyForName(vehicle.name);
          if (rideKey) {
            const key = `ride:${rideKey}`;
            optionPatch[key] = {
              visible: false,
              hourly_rate: currentOptions[key]?.hourly_rate ?? 0,
            };
          }
          const rowKey = `${row.code}:${vehicle.name}`;
          optionPatch[rowKey] = {
            visible: false,
            hourly_rate: currentOptions[rowKey]?.hourly_rate ?? 0,
          };
          continue;
        }

        const next = cleanVariants(variants.filter((name) => name.trim() !== vehicle.name));
        const { error: updateError } = await sb
          .from('service_types')
          .update({ variants: next, updated_at: new Date().toISOString() })
          .eq('id', row.id);
        if (updateError) throw new Error(updateError.message);
        strippedKeys.push(`${row.code}:${vehicle.name}`);
      }

      if (Object.keys(optionPatch).length > 0) {
        await writeSetting('vehicle_options', { ...currentOptions, ...optionPatch });
      }
      if (strippedKeys.length > 0) {
        const strip = (map: Record<string, unknown>) =>
          Object.fromEntries(Object.entries(map).filter(([key]) => !strippedKeys.includes(key)));
        await writeSetting('vehicle_details', strip(await readSetting('vehicle_details', {})));
        await writeSetting('service_art', strip(await readSetting('service_art', {})));
      }
      toast.success(`تم حذف «${vehicle.name}» من الخدمات المحددة`);
      reload();
    } catch (err) {
      toast.error(err instanceof Error ? err.message : 'تعذّر الحذف');
    } finally {
      setBusy(null);
    }
  };

  return (
    <>
      <PageHeader
        title="المركبات"
        subtitle="كل مركبة تظهر مرة واحدة مع النطاقات التي تتاح فيها (داخل المدينة، خارج المدينة، الشحن…). الحفظ هنا يكتب نفس المفاتيح التي يقرأها التطبيق."
        actions={
          <>
            <Link href="/vehicles/edit" className={btnCls}>
              + إضافة مركبة
            </Link>
            <Link href="/vehicle-min-years" className={ghostCls}>
              عمر المركبات
            </Link>
            <button type="button" className={ghostCls} onClick={reload}>
              تحديث
            </button>
          </>
        }
      />

      {error ? <div className="mb-4"><ErrorState message={error} onRetry={reload} /></div> : null}

      <Panel
        title="قائمة المركبات"
        description={`${visible.length} من ${vehicles.length} مركبة — تُبنى من نطاقات الخدمات الحقيقية وإعدادات التطبيق`}
        actions={
          <div className="flex flex-wrap items-end gap-2">
            <Field label="بحث" className="w-44">
              <input
                className={inputCls}
                placeholder="اسم المركبة"
                value={search}
                onChange={(event) => setSearch(event.target.value)}
              />
            </Field>
            <Field label="متاحة لخدمة" className="w-44">
              <select className={inputCls} value={scope} onChange={(event) => setScope(event.target.value)}>
                <option value="all">كل الخدمات</option>
                {groups.map((group) => (
                  <option key={group.code} value={group.code}>
                    {group.label}
                  </option>
                ))}
              </select>
            </Field>
          </div>
        }
      >
        <Tabs
          active={scope}
          onChange={setScope}
          items={[
            { id: 'all', label: 'كل الخدمات' },
            ...groups.map((group) => ({ id: group.code, label: group.label })),
          ]}
        />
        {loading ? (
          <SkeletonTable rows={4} cols={5} />
        ) : visible.length === 0 ? (
          <EmptyState
            icon="🚚"
            title={vehicles.length === 0 ? 'لا توجد مركبات' : 'لا نتائج'}
            message={
              vehicles.length === 0
                ? 'أضف مركبة إلى نطاق داخل المدينة أو خارج المدينة لتظهر في التطبيق.'
                : 'جرّب اسماً آخر أو خدمة أخرى.'
            }
            action={
              <Link href="/vehicles/edit" className={btnCls}>
                + إضافة مركبة
              </Link>
            }
          />
        ) : (
          <>
            <div className="hidden md:block">
              <table className={tableCls}>
                <thead>
                  <tr className="border-b border-line">
                    <th className={thCls}>المركبة</th>
                    <th className={thCls}>متاحة في</th>
                    <th className={thCls}>المقاعد</th>
                    <th className={thCls}>الحمولة (كجم)</th>
                    <th className={thCls}>الحالة</th>
                    <th className={thCls}>إجراءات</th>
                  </tr>
                </thead>
                <tbody>
                  {visible.map((vehicle) => (
                    <tr key={vehicle.key} className="border-b border-line/60">
                      <td className={tdCls}>
                        <div className="flex items-center gap-2">
                          <span className="grid h-10 w-14 place-items-center overflow-hidden rounded-lg border border-line bg-[#0d1626] text-lg">
                            {vehicle.image ? (
                              // eslint-disable-next-line @next/next/no-img-element
                              <img src={vehicle.image} alt={vehicle.name} className="h-full w-full object-cover" />
                            ) : (
                              '🚐'
                            )}
                          </span>
                          <div>
                            <div className="font-semibold">{vehicle.name}</div>
                            <div className="max-w-[220px] truncate text-[11px] text-muted">
                              {vehicle.description || 'بدون وصف'}
                            </div>
                          </div>
                        </div>
                      </td>
                      <td className={tdCls}>
                        <div className="flex flex-wrap gap-1">
                          {vehicle.services.map((service) => (
                            <Badge key={service.code} tone="info">
                              {labelOfRow(service)}
                            </Badge>
                          ))}
                        </div>
                      </td>
                      <td className={tdCls}>{vehicle.seats ?? '—'}</td>
                      <td className={cx(tdCls, 'whitespace-nowrap')}>
                        {vehicle.minWeight ?? 0} – {vehicle.maxWeight ?? 0}
                      </td>
                      <td className={tdCls}>
                        {vehicle.visible ? <Badge tone="ok">متاحة</Badge> : <Badge tone="warn">مخفية</Badge>}
                      </td>
                      <td className={tdCls}>
                        <div className="flex gap-1.5">
                          <Link href={editHref(vehicle)} className={ghostCls}>
                            تعديل
                          </Link>
                          <ConfirmButton
                            label={busy === vehicle.key ? '…' : 'حذف'}
                            title={`حذف «${vehicle.name}»`}
                            message="ستُخفى المركبة من كل النطاقات التي تتاح فيها، وتبقى أسعارها المحفوظة."
                            onConfirm={() => void remove(vehicle)}
                          />
                        </div>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>

            <div className="flex flex-col gap-2 md:hidden">
              {visible.map((vehicle) => (
                <article key={vehicle.key} className="rounded-xl border border-line bg-surface2/60 p-3">
                  <div className="flex items-center justify-between gap-2">
                    <span className="font-semibold text-ink">{vehicle.name}</span>
                    <span className="text-[11px] text-muted">{vehicle.seats ?? '—'} مقعد</span>
                  </div>
                  <div className="mt-1 flex flex-wrap gap-1">
                    {vehicle.services.map((service) => (
                      <Badge key={service.code}>{labelOfRow(service)}</Badge>
                    ))}
                  </div>
                  <div className="mt-2 flex gap-1.5">
                    <Link href={editHref(vehicle)} className={cx(ghostCls, 'mt-2')}>
                      تعديل
                    </Link>
                  </div>
                </article>
              ))}
            </div>
          </>
        )}
      </Panel>
    </>
  );
}
