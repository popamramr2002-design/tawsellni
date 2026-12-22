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
import { CatalogTabs } from '@/components/catalog-tabs';
import {
  allVehicles,
  loadServiceCards,
  loadServiceTypes,
  loadSettingsBundle,
  scopesForCard,
  splitCards,
  vehicleScopeOptions,
  type ServiceCard,
  type ServiceType,
  type Vehicle,
} from '@/lib/catalogue';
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
  const [search, setSearch] = useState('');
  const [scope, setScope] = useState('all');
  const { data, loading, error, reload } = useAsync(loadVehicles, []);

  const vehicles = useMemo(() => data?.vehicles ?? [], [data]);
  const groups = useMemo(() => data?.groups ?? [], [data]);
  const scopeLabels = useMemo(() => data?.scopeLabels ?? {}, [data]);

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

  return (
    <>
      <PageHeader
        title="كتالوج المركبات"
        subtitle="هنا مواصفات المركبة فقط: المقاعد، سنة الموديل، الحمولة والصورة. إظهار المركبة أو إخفاؤها وتسعيرها يتمان من صفحة الخدمة."
        actions={
          <button type="button" className={ghostCls} onClick={reload}>
            تحديث
          </button>
        }
      />

      <CatalogTabs />

      {error ? <div className="mb-4"><ErrorState message={error} onRetry={reload} /></div> : null}

      <Panel
        title="قائمة المركبات"
        description={`${visible.length} من ${vehicles.length} مركبة — كل مركبة مرة واحدة مع الخدمات التي تستخدمها`}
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
          <SkeletonTable rows={4} cols={6} />
        ) : visible.length === 0 ? (
          <EmptyState
            icon="🚚"
            title={vehicles.length === 0 ? 'لا توجد مركبات' : 'لا نتائج'}
            message={
              vehicles.length === 0
                ? 'أضف مركبة من صفحة الخدمة، ثم عدّل مواصفاتها هنا.'
                : 'جرّب اسماً آخر أو خدمة أخرى.'
            }
            action={
              <Link href="/services" className={btnCls}>
                إدارة الخدمات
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
                    <th className={thCls}>أقل سنة إنتاج</th>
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
                          <span className="grid h-10 w-14 place-items-center overflow-hidden rounded-lg border border-line bg-[var(--surface-2)] text-lg">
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
                      <td className={tdCls}>{vehicle.minYear ?? '—'}</td>
                      <td className={cx(tdCls, 'whitespace-nowrap')}>
                        {vehicle.minWeight ?? 0} – {vehicle.maxWeight ?? 0}
                      </td>
                      <td className={tdCls}>
                        {vehicle.visible ? <Badge tone="ok">ظاهرة</Badge> : <Badge tone="warn">مخفية</Badge>}
                      </td>
                      <td className={tdCls}>
                        <Link href={editHref(vehicle)} className={ghostCls}>
                          تعديل المواصفات
                        </Link>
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
                    <span className="text-[11px] text-muted">
                      {vehicle.seats ?? '—'} مقعد · من {vehicle.minYear ?? '—'}
                    </span>
                  </div>
                  <div className="mt-1 flex flex-wrap gap-1">
                    {vehicle.services.map((service) => (
                      <Badge key={service.code}>{labelOfRow(service)}</Badge>
                    ))}
                  </div>
                  <div className="mt-2 flex gap-1.5">
                    <Link href={editHref(vehicle)} className={cx(ghostCls, 'mt-2')}>
                      تعديل المواصفات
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
