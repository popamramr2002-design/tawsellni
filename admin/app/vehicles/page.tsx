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
import { allVehicles, isRideServiceCode, loadServiceTypes, loadSettingsBundle, type Vehicle } from '@/lib/catalogue';
import { requireClient, writeSetting } from '@/lib/settings';
import { useAsync } from '@/lib/use-async';

type Loaded = { vehicles: Vehicle[]; services: { code: string; name: string; variants: string[] | null }[] };

const loadVehicles = async (): Promise<Loaded> => {
  const [types, settings] = await Promise.all([loadServiceTypes(), loadSettingsBundle()]);
  return { vehicles: allVehicles(types, settings), services: types };
};

export default function VehiclesPage() {
  const toast = useToast();
  const [search, setSearch] = useState('');
  const [scope, setScope] = useState('all');
  const [busy, setBusy] = useState<string | null>(null);
  const { data, loading, error, reload } = useAsync(loadVehicles, []);

  const vehicles = useMemo(() => data?.vehicles ?? [], [data]);
  const services = useMemo(() => data?.services ?? [], [data]);
  const scopeServices = useMemo(() => {
    const list = services
      .filter((service) => (service.variants ?? []).length > 0 || service.code === 'ride')
      .map((service) => ({ code: service.code, label: service.name }));
    const hasRideVehicles = vehicles.some((vehicle) => isRideServiceCode(vehicle.serviceCode));
    if (hasRideVehicles && !list.some((service) => service.code === 'ride')) {
      list.unshift({ code: 'ride', label: 'توصيل الركاب' });
    }
    return list;
  }, [services, vehicles]);

  const editHref = (vehicle: Vehicle): string => {
    const ambiguous = vehicles.filter((item) => item.name === vehicle.name).length > 1;
    const param = ambiguous ? 'key' : 'name';
    const value = ambiguous ? vehicle.key : vehicle.name;
    return `/vehicles/edit?${param}=${encodeURIComponent(value)}`;
  };

  const visible = useMemo(() => {
    const q = search.trim();
    return vehicles.filter((vehicle) => {
      if (scope !== 'all' && !vehicle.services.some((service) => service.code === scope)) return false;
      if (!q) return true;
      return vehicle.name.includes(q) || vehicle.description.includes(q);
    });
  }, [vehicles, search, scope]);

  const remove = async (vehicle: Vehicle) => {
    const sb = requireClient();
    setBusy(vehicle.key);
    try {
      const isRide = vehicle.key.startsWith('ride:');
      const shared = vehicle.services.some((service) => !isRideServiceCode(service.code));

      // Shared services list the vehicle by name in `variants`.
      if (shared) {
        const { data: rows, error: readError } = await sb.from('service_types').select('id, code, variants');
        if (readError) throw new Error(readError.message);
        for (const row of (rows ?? []) as { id: string; code: string; variants: string[] | null }[]) {
          const variants = (row.variants ?? []).filter((name) => name.trim() !== vehicle.name);
          if (variants.length === (row.variants ?? []).length) continue;
          const { error: updateError } = await sb
            .from('service_types')
            .update({ variants, updated_at: new Date().toISOString() })
            .eq('id', row.id);
          if (updateError) throw new Error(updateError.message);
        }
      }

      // The ride vehicles (`ride:*`) are toggled, not removed from service_types.
      if (isRide) {
        const { data: row } = await sb
          .from('app_settings')
          .select('value')
          .eq('key', 'vehicle_options')
          .maybeSingle();
        const current = (row?.value ?? {}) as Record<string, { visible: boolean; hourly_rate: number }>;
        const { error } = await sb.from('app_settings').upsert({
          key: 'vehicle_options',
          value: { ...current, [vehicle.key]: { visible: false, hourly_rate: Number(current[vehicle.key]?.hourly_rate ?? 0) } },
          updated_at: new Date().toISOString(),
        });
        if (error) throw new Error(error.message);
      }

      if (!shared) {
        toast.success(isRide ? `تم إخفاء «${vehicle.name}» من التطبيق` : `تم حذف «${vehicle.name}»`);
        reload();
        return;
      }

      // Remove the row(s) that belong to this vehicle.
      const strip = (map: Record<string, unknown>) => {
        const keep = new Set(vehicle.services.map((service) => `${service.code}:${vehicle.name}`));
        keep.add(vehicle.key);
        return Object.fromEntries(Object.entries(map).filter(([key]) => !keep.has(key)));
      };
      await writeSetting('vehicle_details', strip((await readMap('vehicle_details')) ?? {}));
      await writeSetting('service_art', strip((await readMap('service_art')) ?? {}));
      toast.success(
        isRide
          ? `تم إخفاء «${vehicle.name}» من توصيل الركاب وحذفها من الخدمات الأخرى`
          : `تم حذف «${vehicle.name}» من كل الخدمات`,
      );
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
        subtitle="كل المركبات التي يراها الراكب داخل الخدمات، بما فيها مركبات توصيل الركاب (موتوسيكل، ملاكي، توك توك، فان، أتوبيس). كل اسم مركبة يظهر مرة واحدة مع كل الخدمات التي تتاح فيها."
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
        description={`${visible.length} من ${vehicles.length} مركبة — تُبنى من variants في service_types وإعدادات التطبيق`}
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
                {scopeServices.map((service) => (
                  <option key={service.code} value={service.code}>
                    {service.label}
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
            ...scopeServices.map((service) => ({ id: service.code, label: service.label })),
          ]}
        />
        {loading ? (
          <SkeletonTable rows={4} cols={5} />
        ) : visible.length === 0 ? (
          <EmptyState
            icon="🚚"
            title={vehicles.length === 0 ? 'لا توجد مركبات' : 'لا نتائج'}
            message={vehicles.length === 0 ? 'أضف مركبة لتظهر داخل خدمات النقل والشحن.' : 'جرّب اسماً آخر أو خدمة أخرى.'}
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
                              {service.name}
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
                            message={
                              vehicle.key.startsWith('ride:')
                                ? 'ستُخفى المركبة من التطبيق فقط وتبقى بياناتها.'
                                : 'ستُزال المركبة من كل الخدمات وستُحذف صورتها ومواصفاتها.'
                            }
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
                      <Badge key={service.code}>{service.name}</Badge>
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

async function readMap(key: string): Promise<Record<string, unknown> | null> {
  const sb = requireClient();
  const { data } = await sb.from('app_settings').select('value').eq('key', key).maybeSingle();
  return (data?.value as Record<string, unknown> | undefined) ?? null;
}
