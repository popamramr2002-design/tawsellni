'use client';

import { useState } from 'react';
import { Badge, Panel, btnCls, cx, ghostCls, inputCls, Toggle } from './kit';
import type { ServiceCard, ServiceScopeRow, ServiceType } from '@/lib/catalogue';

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
  card: ServiceCard;
  scopes: ServiceScopeRow[];
  fareDrafts: Record<string, FareDraft>;
  onPatchFare: (row: ServiceType, change: Partial<FareDraft>) => void;
  /** The vehicle names of each fare row, keyed by `row.id`. */
  variantDrafts: Record<string, string[]>;
  onAddVariant: (row: ServiceType, name: string) => void;
  onRemoveVariant: (row: ServiceType, name: string) => void;
  vehicleDraft: (row: ServiceType, name: string) => VehicleDraft;
  onPatchVehicle: (row: ServiceType, name: string, change: Partial<VehicleDraft>) => void;
  vehicleImage: (row: ServiceType, name: string) => string | null;
  suggestions: string[];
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
 * 1. the service card summary;
 * 2. one block per scope — «داخل المدينة» and «خارج المدينة» — each with its
 *    own fare row (`service_types`) and its own vehicle list, so a vehicle can
 *    be offered inside the city and hidden outside it;
 * 3. the add/remove/toggle controls the app reads (`variants`, `vehicle_options`,
 *    `vehicle_details`).
 *
 * Edits stay in a draft and are written once on save, so nothing is half-saved.
 */
export function ServiceDetailsPanel({
  card,
  scopes,
  fareDrafts,
  onPatchFare,
  variantDrafts,
  onAddVariant,
  onRemoveVariant,
  vehicleDraft,
  onPatchVehicle,
  vehicleImage,
  suggestions,
  onSave,
  busy = false,
  dirty = false,
  saveLabel = 'حفظ التغييرات',
}: ServiceDetailsProps) {
  const totalVehicles = scopes.reduce((sum, scope) => sum + (variantDrafts[scope.row.id]?.length ?? 0), 0);

  return (
    <div className="flex flex-col gap-4">
      <div className="svc-summary">
        <span
          className="svc-summary-icon"
          style={{ backgroundColor: `${card.color_theme}1f`, color: card.color_theme }}
          aria-hidden
        >
          {card.icon.length <= 2 ? card.icon : '🧩'}
        </span>
        <div className="min-w-0 flex-1">
          <div className="flex flex-wrap items-center gap-2">
            <span className="text-base font-bold text-ink">{card.name_ar}</span>
            <Badge tone={card.active ? 'ok' : 'warn'}>{card.active ? 'ظاهرة' : 'مخفية'}</Badge>
            <span className="font-mono text-[10.5px] text-muted">{card.code}</span>
          </div>
          <p className="m-0 mt-1 text-[12px] text-muted">
            {card.description || 'لكل نطاق سعر ومركباته الخاصة. ما تضيفه هنا يقرأه التطبيق مباشرة.'}
          </p>
        </div>
        <div className="flex flex-col items-end gap-1 text-[11px] text-muted">
          <span>{scopes.length} نطاق · {totalVehicles} مركبة</span>
          <span className="svc-summary-note">الاسم والتصنيف من «تعديل الخدمة»</span>
        </div>
      </div>

      {scopes.length === 0 ? (
        <Panel title="لا توجد نطاقات بعد">
          <p className="m-0 text-xs text-muted">
            هذه الخدمة لا تملك صف تسعير في جدول service_types. أضف لها نطاقًا من صفحة التسعير أو من
            نموذج الخدمة.
          </p>
        </Panel>
      ) : (
        <div className={cx('grid gap-4', scopes.length > 1 ? 'lg:grid-cols-2' : 'grid-cols-1')}>
          {scopes.map(({ row, scope, sharedWith }) => (
            <ScopeCard
              key={row.id}
              card={card}
              row={row}
              scopeLabel={scope.label}
              scopeHint={scope.hint}
              scopeIcon={scope.icon}
              sharedWith={sharedWith}
              fare={
                fareDrafts[row.id] ?? {
                  name: row.name,
                  base_fare: String(row.base_fare ?? 0),
                  per_km: String(row.per_km ?? 0),
                  per_min: String(row.per_min ?? 0),
                  min_fare: String(row.min_fare ?? 0),
                  hourly_rate: String(row.hourly_rate ?? 0),
                  active: row.active,
                }
              }
              onPatchFare={onPatchFare}
              variants={variantDrafts[row.id] ?? []}
              onAddVariant={onAddVariant}
              onRemoveVariant={onRemoveVariant}
              vehicleDraft={vehicleDraft}
              onPatchVehicle={onPatchVehicle}
              vehicleImage={vehicleImage}
              suggestions={suggestions}
            />
          ))}
        </div>
      )}

      <div className="svc-savebar">
        <div className="min-w-0">
          <div className="text-[12.5px] font-semibold text-ink">
            {dirty ? 'توجد تغييرات غير محفوظة.' : 'كل التغييرات محفوظة.'}
          </div>
          <div className="text-[11px] text-muted">
            الحفظ يكتب الأسعار والمركبات الظاهرة لهذه الخدمة فقط.
          </div>
        </div>
        <button
          type="button"
          className={cx(btnCls, !dirty && 'opacity-60')}
          onClick={onSave}
          disabled={busy || !dirty}
        >
          {busy ? 'جارٍ الحفظ…' : saveLabel}
        </button>
      </div>
    </div>
  );
}

function ScopeCard({
  card,
  row,
  scopeLabel,
  scopeHint,
  scopeIcon,
  sharedWith,
  fare,
  onPatchFare,
  variants,
  onAddVariant,
  onRemoveVariant,
  vehicleDraft,
  onPatchVehicle,
  vehicleImage,
  suggestions,
}: {
  card: ServiceCard;
  row: ServiceType;
  scopeLabel: string;
  scopeHint: string;
  scopeIcon: string;
  sharedWith: ServiceCard | null;
  fare: FareDraft;
  onPatchFare: (row: ServiceType, change: Partial<FareDraft>) => void;
  variants: string[];
  onAddVariant: (row: ServiceType, name: string) => void;
  onRemoveVariant: (row: ServiceType, name: string) => void;
  vehicleDraft: (row: ServiceType, name: string) => VehicleDraft;
  onPatchVehicle: (row: ServiceType, name: string, change: Partial<VehicleDraft>) => void;
  vehicleImage: (row: ServiceType, name: string) => string | null;
  suggestions: string[];
}) {
  const [newName, setNewName] = useState('');
  const listId = `vehicles-${row.id}`;

  const add = (raw: string) => {
    const name = raw.trim();
    if (!name || name.includes(':')) return;
    onAddVariant(row, name);
    setNewName('');
  };

  const remaining = suggestions.filter(
    (name) => !variants.some((item) => item.trim() === name.trim()),
  );

  return (
    <section className="svc-scope" data-scope={scopeLabel}>
      <header className="svc-scope-head">
        <span className="svc-scope-icon" aria-hidden>
          {scopeIcon}
        </span>
        <div className="min-w-0 flex-1">
          <div className="flex flex-wrap items-center gap-1.5">
            <h3 className="m-0 text-[14.5px] font-bold text-ink">{scopeLabel}</h3>
            <span className="svc-scope-row">{row.name}</span>
            <span className="font-mono text-[10px] text-muted">{row.code}</span>
          </div>
          <p className="m-0 mt-0.5 text-[11px] text-muted">{scopeHint}</p>
        </div>
        <Toggle
          checked={fare.active}
          onChange={(next) => onPatchFare(row, { active: next })}
          label={`إظهار نطاق ${scopeLabel} في ${card.name_ar}`}
        />
      </header>

      {sharedWith ? (
        <p className="svc-shared">
          هذا النطاق مشترك مع خدمة «{sharedWith.name_ar}» لأن التطبيق يقرأ نفس الصف للمشوار داخل
          المدينة وللمندوب. أي تعديل هنا يظهر في الخدمتين.
        </p>
      ) : null}

      <div className="svc-fares">
        {FARE_FIELDS.map((field) => (
          <label key={field.key} className="flex flex-col gap-1">
            <span className="text-[10.5px] text-muted">{field.label}</span>
            <input
              className={cx(inputCls, 'w-full text-center')}
              dir="ltr"
              inputMode="decimal"
              aria-label={`${row.name} — ${field.key}`}
              value={fare[field.key]}
              onChange={(event) => onPatchFare(row, { [field.key]: event.target.value })}
            />
          </label>
        ))}
      </div>

      <div className="svc-vehicles-head">
        <span className="text-[12.5px] font-semibold text-ink">المركبات داخل «{scopeLabel}»</span>
        <Badge tone="info">{variants.length} مركبة</Badge>
      </div>

      <div className="flex flex-col gap-2">
        {variants.length === 0 ? (
          <p className="svc-empty">لا توجد مركبات في هذا النطاق. أضف مركبة من الأسفل.</p>
        ) : null}

        {variants.map((name) => {
          const draft = vehicleDraft(row, name);
          const image = vehicleImage(row, name);
          return (
            <div key={`${row.code}:${name}`} className="svc-vehicle">
              <div className="flex flex-wrap items-center gap-2">
                <span className="svc-vehicle-thumb" aria-hidden>
                  {image ? (
                    // eslint-disable-next-line @next/next/no-img-element
                    <img src={image} alt="" className="h-full w-full object-cover" />
                  ) : (
                    '🚗'
                  )}
                </span>
                <span className="text-[13px] font-semibold text-ink">{name}</span>
                <Badge tone={draft.visible ? 'ok' : 'warn'}>{draft.visible ? 'متاحة' : 'مخفية'}</Badge>
                <button
                  type="button"
                  className="svc-remove"
                  aria-label={`حذف ${name} من ${row.name}`}
                  title={`حذف ${name} من هذا النطاق`}
                  onClick={() => onRemoveVariant(row, name)}
                >
                  حذف
                </button>
              </div>
              <div className="svc-vehicle-body">
                <Toggle
                  checked={draft.visible}
                  onChange={(next) => onPatchVehicle(row, name, { visible: next })}
                  label={`إظهار ${name} في ${row.name}`}
                />
                <label className="flex min-w-[220px] flex-1 flex-col gap-1">
                  <span className="text-[10.5px] text-muted">وصف المركبة</span>
                  <input
                    className={cx(inputCls, 'w-full')}
                    aria-label={`وصف ${name} في ${row.name}`}
                    placeholder="يظهر للراكب في شاشة الاختيار"
                    value={draft.description}
                    onChange={(event) =>
                      onPatchVehicle(row, name, { description: event.target.value })
                    }
                  />
                </label>
                <label className="flex flex-col gap-1">
                  <span className="text-[10.5px] text-muted">بالساعة (ج.م)</span>
                  <input
                    className={cx(inputCls, 'w-24 text-center')}
                    type="number"
                    min={0}
                    dir="ltr"
                    aria-label={`سعر الساعة لـ ${name} في ${row.name}`}
                    value={draft.hourlyRate}
                    onChange={(event) =>
                      onPatchVehicle(row, name, { hourlyRate: Number(event.target.value) || 0 })
                    }
                  />
                </label>
              </div>
            </div>
          );
        })}
      </div>

      <div className="svc-add">
        <input
          className={cx(inputCls, 'min-w-0 flex-1')}
          list={listId}
          placeholder={`أضف مركبة إلى «${scopeLabel}» (مثال: موتوسيكل)`}
          aria-label={`مركبة جديدة في ${row.name}`}
          value={newName}
          onChange={(event) => setNewName(event.target.value)}
          onKeyDown={(event) => {
            if (event.key === 'Enter') {
              event.preventDefault();
              add(newName);
            }
          }}
        />
        <datalist id={listId}>
          {remaining.map((name) => (
            <option key={name} value={name} />
          ))}
        </datalist>
        <button
          type="button"
          className={ghostCls}
          aria-label={`إضافة إلى ${row.name}`}
          onClick={() => add(newName)}
          disabled={newName.trim().length === 0}
        >
          + إضافة
        </button>
        {remaining.length > 0 ? (
          <div className="svc-chips">
            {remaining.slice(0, 8).map((name) => (
              <button
                key={name}
                type="button"
                className="svc-chip"
                aria-label={`إضافة ${name} إلى ${row.name}`}
                onClick={() => add(name)}
              >
                + {name}
              </button>
            ))}
          </div>
        ) : null}
      </div>
    </section>
  );
}
