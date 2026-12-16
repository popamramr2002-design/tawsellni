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
import { readSetting, requireClient, writeSetting } from '@/lib/settings';
import { useAsync } from '@/lib/use-async';

type ServiceType = { id: string; code: string; name: string; variants: string[] | null; sort_order: number };
type VehicleDetail = { seats?: number; max_weight_kg?: number; min_weight_kg?: number; description?: string; note?: string };
type Art = { image?: string; icon?: string };

export type Vehicle = {
  name: string;
  services: { code: string; name: string }[];
  seats: number | null;
  minWeight: number | null;
  maxWeight: number | null;
  description: string;
  image: string | null;
};

const loadVehicles = async () => {
  const sb = requireClient();
  const { data, error } = await sb
    .from('service_types')
    .select('id, code, name, variants, sort_order')
    .order('sort_order', { ascending: true });
  if (error) throw new Error(`تعذّر تحميل المركبات: ${error.message}`);
  const services = (data ?? []) as ServiceType[];
  const details = await readSetting<Record<string, VehicleDetail>>('vehicle_details', {});
  const art = await readSetting<Record<string, Art>>('service_art', {});

  const byName = new Map<string, Vehicle>();
  for (const service of services) {
    for (const variant of service.variants ?? []) {
      const key = `${service.code}:${variant}`;
      const detail = details[key] ?? {};
      const image = art[key]?.image ?? null;
      const current = byName.get(variant);
      if (!current) {
        byName.set(variant, {
          name: variant,
          services: [{ code: service.code, name: service.name }],
          seats: detail.seats ?? null,
          minWeight: detail.min_weight_kg ?? null,
          maxWeight: detail.max_weight_kg ?? null,
          description: detail.description ?? '',
          image,
        });
      } else {
        current.services.push({ code: service.code, name: service.name });
        if (!current.image && image) current.image = image;
        if (current.seats == null && detail.seats != null) current.seats = detail.seats;
      }
    }
  }
  return {
    vehicles: [...byName.values()].sort((a, b) => a.name.localeCompare(b.name, 'ar')),
    services,
  };
};

export default function VehiclesPage() {
  const toast = useToast();
  const [search, setSearch] = useState('');
  const [scope, setScope] = useState('all');
  const [busy, setBusy] = useState<string | null>(null);
  const { data, loading, error, reload } = useAsync(loadVehicles, []);

  const vehicles = useMemo(() => data?.vehicles ?? [], [data]);
  const services = useMemo(() => data?.services ?? [], [data]);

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
    setBusy(vehicle.name);
    try {
      const { data: rows, error: readError } = await sb.from('service_types').select('id, code, variants');
      if (readError) throw new Error(readError.message);
      for (const row of (rows ?? []) as { id: string; code: string; variants: string[] | null }[]) {
        const variants = row.variants ?? [];
        if (!variants.includes(vehicle.name)) continue;
        const { error: updateError } = await sb
          .from('service_types')
          .update({ variants: variants.filter((name) => name !== vehicle.name), updated_at: new Date().toISOString() })
          .eq('id', row.id);
        if (updateError) throw new Error(updateError.message);
      }
      const details = await readSetting<Record<string, VehicleDetail>>('vehicle_details', {});
      const art = await readSetting<Record<string, Art>>('service_art', {});
      const strip = (map: Record<string, unknown>) =>
        Object.fromEntries(Object.entries(map).filter(([key]) => !key.endsWith(`:${vehicle.name}`)));
      await writeSetting('vehicle_details', strip(details));
      await writeSetting('service_art', strip(art));
      toast.success(`تم حذف «${vehicle.name}» من كل الخدمات`);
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
        subtitle="أنواع المركبات التي يراها الراكب داخل كل خدمة. الإتاحة تعني ظهور المركبة في خدمة معيّنة، والصور والمواصفات يقرأها التطبيق من app_settings."
        actions={
          <>
            <Link href="/vehicles/edit" className={btnCls}>
              + إضافة مركبة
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
        description={`${visible.length} من ${vehicles.length} مركبة — تُبنى من variants في جدول service_types`}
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
                {services
                  .filter((service) => (service.variants ?? []).length > 0)
                  .map((service) => (
                    <option key={service.code} value={service.code}>
                      {service.name}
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
            ...services
              .filter((service) => (service.variants ?? []).length > 0)
              .map((service) => ({ id: service.code, label: service.name })),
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
                ? 'أضف مركبة لتظهر داخل خدمات النقل والشحن.'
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
                    <th className={thCls}>إجراءات</th>
                  </tr>
                </thead>
                <tbody>
                  {visible.map((vehicle) => (
                    <tr key={vehicle.name} className="border-b border-line/60">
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
                        <div className="flex gap-1.5">
                          <Link href={`/vehicles/edit?name=${encodeURIComponent(vehicle.name)}`} className={ghostCls}>
                            تعديل
                          </Link>
                          <ConfirmButton
                            label={busy === vehicle.name ? '…' : 'حذف'}
                            title={`حذف «${vehicle.name}»`}
                            message="ستُزال المركبة من كل الخدمات وستُحذف صورتها ومواصفاتها."
                            onConfirm={() => remove(vehicle)}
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
                <article key={vehicle.name} className="rounded-xl border border-line bg-surface2/60 p-3">
                  <div className="flex items-center justify-between gap-2">
                    <span className="font-semibold text-ink">{vehicle.name}</span>
                    <span className="text-[11px] text-muted">{vehicle.seats ?? '—'} مقعد</span>
                  </div>
                  <div className="mt-1 flex flex-wrap gap-1">
                    {vehicle.services.map((service) => (
                      <Badge key={service.code}>{service.name}</Badge>
                    ))}
                  </div>
                  <Link
                    href={`/vehicles/edit?name=${encodeURIComponent(vehicle.name)}`}
                    className={cx(ghostCls, 'mt-2')}
                  >
                    تعديل
                  </Link>
                </article>
              ))}
            </div>
          </>
        )}
      </Panel>
    </>
  );
}
