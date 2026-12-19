'use client';

import { Badge, Panel, btnCls, cx, inputCls, Toggle } from './kit';
import type { ServiceCard, ServiceType, Vehicle } from '@/lib/catalogue';

export type VehicleDraft = {
  description: string;
  visible: boolean;
  hourlyRate: number;
};

export type FareDraft = {
  name: string;
  base_fare: string;
  per_km: string;
  per_min: string;
  min_fare: string;
  hourly_rate: string;
  active: boolean;
};

export type ServiceDetailsProps = {
  card: ServiceCard | null;
  type: ServiceType | null;
  types?: ServiceType[];
  fareDrafts?: Record<string, FareDraft>;
  onPatchFare?: (type: ServiceType, change: Partial<FareDraft>) => void;
  vehicles: Vehicle[];
  drafts: Record<string, VehicleDraft>;
  onToggleVehicle: (vehicle: Vehicle) => void;
  onPatchDescription: (vehicle: Vehicle, value: string) => void;
  onSetRate: (vehicle: Vehicle, rate: number) => void;
  onSave: () => void;
  busy?: boolean;
  dirty?: boolean;
  saveLabel?: string;
};

const FARE_FIELDS: { key: 'base_fare' | 'per_km' | 'per_min' | 'min_fare' | 'hourly_rate'; label: string }[] = [
  { key: 'base_fare', label: 'أساسي' },
  { key: 'per_km', label: 'للكيلومتر' },
  { key: 'per_min', label: 'للدقيقة' },
  { key: 'min_fare', label: 'أقل سعر' },
  { key: 'hourly_rate', label: 'بالساعة' },
];

/**
 * Everything that belongs to one service, in one screen:
 * 1. the card — name, description, category, pricing model, the behaviour
 *    switches and the sort order;
 * 2. the fare rows (`service_types`) that belong to this card only, with their
 *    prices and show/hide switch — never shown as separate services;
 * 3. the vehicles — every variant the service lists, with its description and
 *    the show/hide switch the app reads.
 *
 * The page keeps the edited values in a draft and writes them once on save, so
 * a change is never applied halfway.
 */
export function ServiceDetailsPanel({
  card,
  type,
  types,
  fareDrafts,
  onPatchFare,
  vehicles,
  drafts,
  onToggleVehicle,
  onPatchDescription,
  onSetRate,
  onSave,
  busy = false,
  dirty = false,
  saveLabel = 'حفظ التغييرات',
}: ServiceDetailsProps) {
  if (!card && !type) {
    return <p className="text-sm text-muted">لا توجد بيانات لهذه الخدمة.</p>;
  }

  const fareRows = types ?? (type ? [type] : []);

  return (
    <div className="flex flex-col gap-4">
      <Panel
        title="بطاقة الخدمة"
        description="الاسم والوصف والتصنيف ونموذج التسعير تُعدّل من نموذج الخدمة ( /services/edit ). هذا القسم يدير فئات التسعير والمركبات التابعة للخدمة فقط."
      >
        <p className="m-0 text-xs text-muted">
          {`${card?.name_ar ?? type?.name ?? ''} · ${card?.code ?? type?.code ?? ''} · `}
          {card?.category ?? '—'} · {card?.pricing_model ?? '—'}
        </p>
      </Panel>

      <Panel
        title="فئات التسعير التابعة للخدمة"
        description={`${fareRows.length} فئة تسعير مرتبطة بهذه الخدمة في جدول service_types. هذه فئات داخل الخدمة وليست خدمات منفصلة.`}
      >
        {fareRows.length === 0 ? (
          <p className="m-0 text-xs text-muted">لا توجد فئات تسعير مرتبطة بهذه الخدمة.</p>
        ) : (
          <div className="flex flex-col gap-2">
            {fareRows.map((row) => {
              const draft: FareDraft = fareDrafts?.[row.id] ?? {
                name: row.name,
                base_fare: String(row.base_fare ?? 0),
                per_km: String(row.per_km ?? 0),
                per_min: String(row.per_min ?? 0),
                min_fare: String(row.min_fare ?? 0),
                hourly_rate: String(row.hourly_rate ?? 0),
                active: row.active,
              };
              return (
                <div key={row.id} className="rounded-xl border border-line bg-surface2/60 px-3 py-2">
                  <div className="flex flex-wrap items-center gap-2">
                    <span className="text-sm font-semibold">{draft.name}</span>
                    <span className="font-mono text-[10px] text-muted">{row.code}</span>
                    <Badge tone={draft.active ? 'ok' : 'warn'}>{draft.active ? 'ظاهرة' : 'مخفية'}</Badge>
                    <Toggle
                      checked={draft.active}
                      onChange={(next) => onPatchFare?.(row, { active: next })}
                      label={`إظهار فئة ${row.name}`}
                    />
                  </div>
                  <div className="mt-2 grid grid-cols-2 gap-2 sm:grid-cols-5">
                    {FARE_FIELDS.map((field) => (
                      <label key={field.key} className="flex flex-col gap-1">
                        <span className="text-[10.5px] text-muted">{field.label}</span>
                        <input
                          className={cx(inputCls, 'w-full')}
                          dir="ltr"
                          inputMode="decimal"
                          aria-label={`${row.name} — ${field.key}`}
                          value={draft[field.key]}
                          onChange={(event) => onPatchFare?.(row, { [field.key]: event.target.value })}
                        />
                      </label>
                    ))}
                  </div>
                </div>
              );
            })}
          </div>
        )}
      </Panel>

      <Panel
        title="المركبات داخل الخدمة"
        description={`${vehicles.length} مركبة. ما دام الإظهار مفعّلًا يظهر الراكب لها؛ وصف المركبة وحمولتها يظهر في شاشة التفاصيل.`}
      >
        <div className="flex flex-col gap-2">
          {vehicles.length === 0 ? (
            <p className="m-0 text-xs text-muted">
              لا توجد مركبات لهذه الخدمة. أضفها من صفحة المركبات أو في نموذج الخدمة.
            </p>
          ) : null}
          {vehicles.map((vehicle) => {
            const draft = drafts[vehicle.key] ?? {
              description: vehicle.description,
              visible: vehicle.visible,
              hourlyRate: vehicle.hourlyRate ?? 0,
            };
            return (
              <div
                key={vehicle.key}
                className="flex flex-wrap items-start gap-3 rounded-xl border border-line bg-surface2/60 px-3 py-2"
              >
                <div className="grid h-10 w-10 flex-none place-items-center overflow-hidden rounded-lg border border-line bg-[#0d1626] text-base">
                  {vehicle.image ? (
                    // eslint-disable-next-line @next/next/no-img-element
                    <img src={vehicle.image} alt="" className="h-full w-full object-cover" />
                  ) : (
                    '🚐'
                  )}
                </div>
                <div className="min-w-[200px] flex-1">
                  <div className="flex flex-wrap items-center gap-2">
                    <span className="text-sm font-semibold">{vehicle.name}</span>
                    <Badge tone={draft.visible ? 'ok' : 'warn'}>{draft.visible ? 'متاحة' : 'مخفية'}</Badge>
                    <span className="text-[11px] text-muted">
                      المقاعد: {vehicle.seats ?? '—'} · الحمولة: {vehicle.minWeight ?? 0}–{vehicle.maxWeight ?? 0} كجم
                    </span>
                  </div>
                  <input
                    className={cx(inputCls, 'mt-1.5')}
                    aria-label={`وصف ${vehicle.name} في ${card?.name_ar ?? 'الخدمة'}`}
                    placeholder="وصف المركبة للراكب"
                    value={draft.description}
                    onChange={(event) => onPatchDescription(vehicle, event.target.value)}
                  />
                </div>
                <div className="flex items-center gap-3">
                  <Toggle
                    checked={draft.visible}
                    onChange={() => onToggleVehicle(vehicle)}
                    label={`إظهار ${vehicle.name} في ${card?.name_ar ?? 'الخدمة'}`}
                    hint={!draft.visible ? 'التطبيق لا يعرضها.' : undefined}
                  />
                  <label className="flex flex-col gap-1">
                    <span className="text-[11px] text-muted">بالساعة (ج.م)</span>
                    <input
                      className={cx(inputCls, 'w-28')}
                      type="number"
                      min={0}
                      aria-label={`سعر الساعة لـ ${vehicle.name}`}
                      value={draft.hourlyRate}
                      onChange={(event) => onSetRate(vehicle, Number(event.target.value) || 0)}
                    />
                  </label>
                </div>
              </div>
            );
          })}
        </div>
      </Panel>

      <div className="flex flex-wrap items-center gap-2">
        <button
          type="button"
          className={cx(btnCls, !dirty && 'opacity-60')}
          onClick={onSave}
          disabled={busy || !dirty}
        >
          {busy ? 'جارٍ الحفظ…' : saveLabel}
        </button>
        <span className="text-[11px] text-muted">
          {dirty ? 'توجد تغييرات غير محفوظة.' : 'لا تغييرات غير محفوظة.'}
        </span>
      </div>
    </div>
  );
}
