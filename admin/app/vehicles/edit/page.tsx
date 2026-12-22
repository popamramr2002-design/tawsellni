'use client';

import Link from 'next/link';
import { useRouter, useSearchParams } from 'next/navigation';
import { Suspense, useEffect, useMemo, useState } from 'react';
import { useForm } from 'react-hook-form';
import { zodResolver } from '@hookform/resolvers/zod';
import { z } from 'zod';
import {
  BackLink,
  Field,
  PageHeader,
  Panel,
  Skeleton,
  btnCls,
  cx,
  ghostCls,
  inputCls,
} from '@/components/kit';
import { ImageField } from '@/components/image-field';
import { useToast } from '@/components/toast';
import { BUCKETS } from '@/lib/constants';
import {
  allVehicles,
  cardForType,
  cleanVariants,
  isRideScopeCode,
  legacyVehicleTypeForName,
  loadServiceCards,
  loadServiceTypes,
  loadSettingsBundle,
  rideKeyForName,
  vehicleScopeOptions,
  type VehicleOption,
} from '@/lib/catalogue';
import { readSetting, requireClient, writeSetting } from '@/lib/settings';
import { useAsync } from '@/lib/use-async';

type VehicleDetail = {
  seats?: number;
  max_weight_kg?: number;
  min_weight_kg?: number;
  min_year?: number;
  description?: string;
  note?: string;
  /**
   * This vehicle's own fare inside this service. When set it wins over the
   * `service_types` scope row on the pricing page, which stays the default for
   * every vehicle in the scope. The app reads it through `VehicleFareResolver`,
   * so the price on the rider's card is the price saved here.
   */
  base_fare?: number;
  per_km?: number;
};
type Art = { image?: string; icon?: string };

const schema = z
  .object({
    name: z.string().trim().min(1, 'اسم المركبة مطلوب').max(30, '٣٠ حرفًا كحد أقصى'),
    seats: z.string().regex(/^\d{1,2}$/, 'عدد المقاعد من ١ إلى ٦٠'),
    min_weight_kg: z.string().regex(/^\d{1,5}$/, 'رقم صحيح'),
    max_weight_kg: z.string().regex(/^\d{1,5}$/, 'رقم صحيح'),
    min_year: z.string().regex(/^\d{4}$/, 'سنة موديل من ٤ أرقام'),
    description: z.string().max(200, 'الحد الأقصى ٢٠٠ حرف'),
    note: z.string().max(200, 'الحد الأقصى ٢٠٠ حرف'),
    base_fare: z
      .string()
      .regex(/^(\d{1,6}(\.\d{1,2})?)?$/, 'رقم موجب، أو اتركه فارغًا لسعر الخدمة'),
    per_km: z
      .string()
      .regex(/^(\d{1,6}(\.\d{1,2})?)?$/, 'رقم موجب، أو اتركه فارغًا لسعر الخدمة'),
    image: z.string(),
  })
  .refine((values) => Number(values.min_weight_kg) <= Number(values.max_weight_kg), {
    path: ['max_weight_kg'],
    message: 'أقصى حمولة يجب ألا تقل عن أدناها',
  })
  .refine(
    (values) => {
      const year = Number(values.min_year);
      return year >= 1980 && year <= new Date().getFullYear();
    },
    { path: ['min_year'], message: 'اكتب سنة بين 1980 والسنة الحالية' },
  );

type VehicleForm = z.infer<typeof schema>;

const EMPTY: VehicleForm = {
  name: '',
  seats: '4',
  min_weight_kg: '1',
  max_weight_kg: '100',
  min_year: '2009',
  description: '',
  note: '',
  base_fare: '',
  per_km: '',
  image: '',
};

function VehicleEditScreen() {
  const router = useRouter();
  const params = useSearchParams();
  const toast = useToast();
  const original = params.get('name') ?? params.get('key');
  const [saving, setSaving] = useState(false);

  const { data, loading, error, reload } = useAsync(async () => {
    const [cards, services, settings] = await Promise.all([
      loadServiceCards(),
      loadServiceTypes(),
      loadSettingsBundle(),
    ]);
    const options = vehicleScopeOptions(cards, services);
    const all = allVehicles(services, settings, cards);
    const byKey = all.find((vehicle) => vehicle.key === original) ?? null;
    const byName = all.filter((vehicle) => vehicle.name === original);
    const match = byKey ?? byName[0] ?? null;
    const name = match?.name ?? '';
    // Only the real scopes (inside/outside the city, freight …) are offered.
    // Legacy fare rows are never listed, so adding a vehicle cannot create an
    // item under a service that does not exist.
    const scopes = match
      ? options
          .filter((option) => cleanVariants(option.row.variants).some((item) => item === name))
          .map((option) => option.code)
      : [];
    const keys = match
      ? [
          ...scopes.map((code) => `${code}:${name}`),
          ...(scopes.some(isRideScopeCode) && rideKeyForName(name)
            ? [`ride:${rideKeyForName(name)}`]
            : []),
        ]
      : [];
    const detail: VehicleDetail = {};
    for (const entryKey of keys) {
      const found = settings.details[entryKey] ?? {};
      if (detail.seats == null && found.seats != null) detail.seats = found.seats;
      if (detail.min_weight_kg == null && found.min_weight_kg != null) {
        detail.min_weight_kg = found.min_weight_kg;
      }
      if (detail.max_weight_kg == null && found.max_weight_kg != null) {
        detail.max_weight_kg = found.max_weight_kg;
      }
      if (detail.min_year == null && found.min_year != null) detail.min_year = found.min_year;
      if (!detail.description && found.description) detail.description = found.description;
      if (!detail.note && found.note) detail.note = found.note;
      if (detail.base_fare == null && found.base_fare != null) detail.base_fare = found.base_fare;
      if (detail.per_km == null && found.per_km != null) detail.per_km = found.per_km;
    }
    const image = keys.map((entryKey) => settings.art[entryKey]?.image ?? '').find(Boolean) ?? '';
    const scopePages = scopes.map((scopeCode) => {
      const option = options.find((item) => item.code === scopeCode);
      return {
        code: scopeCode,
        cardCode: option ? cardForType(option.row, cards)?.code ?? option.code : scopeCode,
        label: option?.label ?? scopeCode,
      };
    });
    return { options, match, scopes, scopePages, detail, image };
  }, [original]);

  const options = useMemo(() => data?.options ?? [], [data]);

  const {
    register,
    handleSubmit,
    reset,
    watch,
    setValue,
    formState: { errors, isDirty },
  } = useForm<VehicleForm>({ resolver: zodResolver(schema), defaultValues: EMPTY });

  useEffect(() => {
    if (!data) return;
    reset({
      name: data.match?.name ?? '',
      seats: String(data.detail.seats ?? EMPTY.seats),
      min_weight_kg: String(data.detail.min_weight_kg ?? EMPTY.min_weight_kg),
      max_weight_kg: String(data.detail.max_weight_kg ?? EMPTY.max_weight_kg),
      min_year: String(data.detail.min_year ?? EMPTY.min_year),
      description: data.detail.description ?? '',
      note: data.detail.note ?? '',
      base_fare: data.detail.base_fare == null ? '' : String(data.detail.base_fare),
      per_km: data.detail.per_km == null ? '' : String(data.detail.per_km),
      image: data.image ?? '',
    });
  }, [data, reset]);

  const values = watch();

  const save = handleSubmit(async (form) => {
    const selected = data?.scopes ?? [];
    if (selected.length === 0) {
      toast.error('أضف المركبة إلى نطاق من صفحة الخدمة أولًا.');
      return;
    }
    const sb = requireClient();
    setSaving(true);
    try {
      const { data: rows, error: readError } = await sb
        .from('service_types')
        .select('id, code, variants');
      if (readError) throw new Error(readError.message);
      const serviceCodes = new Set(options.map((option) => option.code));
      // Only real scope rows (inside/outside city, freight, parcels …) may be
      // edited here. Legacy fare rows (sedan, premium, scooter, pickup) are
      // never services, so a vehicle can never leak into one of them.
      const allowedCodes = new Set([
        ...serviceCodes,
        'inside_city',
        'intercity',
        'freight',
        'parcel',
        'market',
        'school',
      ]);
      const services = ((rows ?? []) as { id: string; code: string; variants: string[] | null }[]).filter(
        (row) => allowedCodes.has(row.code),
      );
      const existingName = data?.match?.name ?? '';
      const newName = form.name.trim();
      const oldName = existingName || original || '';

      for (const service of services) {
        const current = service.variants ?? [];
        const withoutOld = oldName
          ? current.filter((name) => name.trim() !== oldName)
          : [...current];
        const shouldInclude = selected.includes(service.code);
        const next =
          shouldInclude && !withoutOld.includes(newName) ? [...withoutOld, newName] : withoutOld;
        const changed =
          next.length !== current.length || next.some((name, index) => name !== current[index]);
        if (!changed) continue;
        const { error: updateError } = await sb
          .from('service_types')
          .update({ variants: next, updated_at: new Date().toISOString() })
          .eq('id', service.id);
        if (updateError) throw new Error(updateError.message);
      }

      const details = await readSetting<Record<string, VehicleDetail>>('vehicle_details', {});
      const art = await readSetting<Record<string, Art>>('service_art', {});
      const currentOptions = await readSetting<Record<string, VehicleOption>>('vehicle_options', {});
      const payload: VehicleDetail = {
        seats: Number(form.seats),
        min_weight_kg: Number(form.min_weight_kg),
        max_weight_kg: Number(form.max_weight_kg),
        min_year: Number(form.min_year),
        description: form.description.trim() || undefined,
        note: form.note.trim() || undefined,
        // Empty means "use the service's fare", not zero.
        ...(form.base_fare.trim() === '' ? {} : { base_fare: Number(form.base_fare) }),
        ...(form.per_km.trim() === '' ? {} : { per_km: Number(form.per_km) }),
      };

      const optionCodes = options.length > 0 ? options.map((option) => option.code) : [...selected];
      const oldRideKey = oldName && selected.some(isRideScopeCode) ? rideKeyForName(oldName) : null;
      const newRideKey = selected.some(isRideScopeCode) ? rideKeyForName(newName) : null;
      const oldKeys = oldName
        ? [
            ...optionCodes.map((code) => `${code}:${oldName}`),
            ...(oldRideKey ? [`ride:${oldRideKey}`] : []),
          ]
        : [];
      const keepRideKey = oldRideKey && oldRideKey === newRideKey ? `ride:${oldRideKey}` : null;
      const stripKeys = oldKeys.filter((key) => key !== keepRideKey);

      const nextDetails: Record<string, VehicleDetail> = {};
      for (const [key, value] of Object.entries(details)) {
        if (stripKeys.includes(key)) continue;
        nextDetails[key] = value;
      }
      const nextArt: Record<string, Art> = {};
      for (const [key, value] of Object.entries(art)) {
        if (stripKeys.includes(key)) continue;
        nextArt[key] = value;
      }
      const nextOptions: Record<string, VehicleOption> = { ...currentOptions };
      for (const key of oldKeys) {
        if (key === keepRideKey) continue;
        delete nextOptions[key];
      }
      // The scope flag (`inside_city:فان` …) is the source of truth shared by
      // Services, Vehicles and the app, so editing a vehicle here keeps a scope
      // the admin hid instead of switching it back on.
      const preserveVisibility = oldName !== '' && oldName === newName;
      const rideHourly = newRideKey ? currentOptions[`ride:${newRideKey}`]?.hourly_rate : undefined;
      for (const code of selected) {
        const key = `${code}:${newName}`;
        nextDetails[key] = { ...(nextDetails[key] ?? payload), ...payload };
        if (form.image) nextArt[key] = { ...(nextArt[key] ?? {}), image: form.image };
        const previous = preserveVisibility ? currentOptions[key] : undefined;
        nextOptions[key] = {
          visible: previous?.visible ?? true,
          hourly_rate: previous?.hourly_rate ?? rideHourly ?? 0,
        };
      }
      // A ride scope no longer selected keeps a hidden scope flag, so the
      // legacy `ride:<key>` fallback cannot show the vehicle in that scope.
      if (oldName !== '' && oldName === newName) {
        for (const code of optionCodes) {
          if (!isRideScopeCode(code) || selected.includes(code)) continue;
          const key = `${code}:${newName}`;
          nextOptions[key] = {
            visible: false,
            hourly_rate: currentOptions[key]?.hourly_rate ?? rideHourly ?? 0,
          };
        }
      }
      if (oldRideKey && oldRideKey !== newRideKey) {
        // Renamed or removed from the ride scopes: hide the old booking card.
        const key = `ride:${oldRideKey}`;
        nextOptions[key] = {
          visible: false,
          hourly_rate: currentOptions[key]?.hourly_rate ?? 0,
        };
      }
      if (newRideKey) {
        const key = `ride:${newRideKey}`;
        nextDetails[key] = { ...(nextDetails[key] ?? payload), ...payload };
        if (form.image) nextArt[key] = { ...(nextArt[key] ?? {}), image: form.image };
        const rideVisible = selected
          .filter(isRideScopeCode)
          .some((code) => nextOptions[`${code}:${newName}`]?.visible !== false);
        nextOptions[key] = {
          visible: rideVisible,
          hourly_rate: currentOptions[key]?.hourly_rate ?? 0,
        };
      }

      await writeSetting('vehicle_options', nextOptions);
      await writeSetting('vehicle_details', nextDetails);
      await writeSetting('service_art', nextArt);

      // The captain onboarding step reads the legacy `vehicle_min_years` map
      // (scooter / sedan / suv / pickup / truck). Keep it in step with the
      // per-vehicle value the admin just saved.
      const legacyType = legacyVehicleTypeForName(newName);
      if (legacyType) {
        const minYears = await readSetting<Record<string, number>>('vehicle_min_years', {});
        await writeSetting('vehicle_min_years', { ...minYears, [legacyType]: Number(form.min_year) });
      }
      toast.success(original ? `تم حفظ «${newName}»` : `تمت إضافة «${newName}»`);
      reset(form);
      router.push('/vehicles');
    } catch (err) {
      toast.error(err instanceof Error ? err.message : 'تعذّر الحفظ');
    } finally {
      setSaving(false);
    }
  });

  if (loading) {
    return (
      <>
        <PageHeader title="تعديل المركبة" />
        <Skeleton className="h-64" />
      </>
    );
  }

  if (error) {
    return (
      <>
        <PageHeader title="تعديل المركبة" />
        <Panel>
          <p className="m-0 text-sm text-danger">{error}</p>
          <button type="button" className={cx(ghostCls, 'mt-3')} onClick={reload}>
            إعادة المحاولة
          </button>
        </Panel>
      </>
    );
  }

  if (!original) {
    return (
      <>
        <PageHeader
          title="إضافة مركبة"
          subtitle="أضف المركبة من صفحة الخدمة، ثم عدّل مواصفاتها هنا."
        />
        <Panel title="المركبة تُضاف من الخدمة">
          <p className="m-0 text-xs leading-relaxed text-muted">
            افتح الخدمة التي تريد إضافة المركبة إليها، ثم اختر النطاق وأضف المركبة. بعد ذلك يمكنك
            تعديل المقاعد وسنة الموديل والحمولة والصورة من هنا.
          </p>
          <Link href="/services" className={cx(btnCls, 'mt-3')}>
            فتح الخدمات
          </Link>
        </Panel>
      </>
    );
  }

  return (
    <>
      <div className="mb-2">
        <BackLink href="/vehicles" label="المركبات" />
      </div>
      <PageHeader
        title={original ? `تعديل: ${data?.match?.name ?? original}` : 'إضافة مركبة'}
        subtitle="هنا مواصفات المركبة فقط: المقاعد، سنة الموديل، الحمولة والصورة. الإتاحة والإظهار تُدار من صفحة الخدمة."
        actions={
          <>
            <button type="button" className={ghostCls} onClick={() => router.push('/vehicles')}>
              إلغاء
            </button>
            <button type="submit" form="vehicle-form" className={btnCls} disabled={saving}>
              {saving ? 'جارٍ الحفظ…' : 'حفظ'}
            </button>
          </>
        }
      />

      <form id="vehicle-form" onSubmit={save} className="grid gap-4 lg:grid-cols-[1fr_300px]">
        <div className="flex flex-col gap-4">
          <Panel title="البيانات">
            <div className="grid gap-3 sm:grid-cols-2">
              <Field label="اسم المركبة *" error={errors.name?.message} hint="مثال: فان، ربع نقل، موتوسيكل">
                <input className={inputCls} {...register('name')} />
              </Field>
              <Field label="عدد المقاعد *" error={errors.seats?.message}>
                <input className={inputCls} dir="ltr" inputMode="numeric" {...register('seats')} />
              </Field>
              <Field label="أقل حمولة (كجم)" error={errors.min_weight_kg?.message}>
                <input className={inputCls} dir="ltr" inputMode="numeric" {...register('min_weight_kg')} />
              </Field>
              <Field label="أقصى حمولة (كجم)" error={errors.max_weight_kg?.message}>
                <input className={inputCls} dir="ltr" inputMode="numeric" {...register('max_weight_kg')} />
              </Field>
              <Field
                label="أقل سنة إنتاج مسموحة (الموديل) *"
                error={errors.min_year?.message}
                hint="أقدم موديل مقبول لهذه المركبة — مثل 2009"
              >
                <input className={inputCls} dir="ltr" inputMode="numeric" {...register('min_year')} />
              </Field>
              <Field label="الوصف" error={errors.description?.message} hint={`${values.description.length}/200`}>
                <textarea className={cx(inputCls, 'h-20')} maxLength={200} {...register('description')} />
              </Field>
              <Field label="ملاحظة للراكب" error={errors.note?.message} hint={`${values.note.length}/200`}>
                <textarea className={cx(inputCls, 'h-20')} maxLength={200} {...register('note')} />
              </Field>
              <Field
                label="سعر افتتاح الرحلة لهذه المركبة (ج.م)"
                error={errors.base_fare?.message}
                hint="اتركه فارغًا ليأخذ سعر الخدمة من صفحة التسعير"
              >
                <input className={inputCls} dir="ltr" inputMode="decimal" {...register('base_fare')} />
              </Field>
              <Field
                label="سعر الكيلومتر لهذه المركبة (ج.م)"
                error={errors.per_km?.message}
                hint="اتركه فارغًا ليأخذ سعر الخدمة من صفحة التسعير"
              >
                <input className={inputCls} dir="ltr" inputMode="decimal" {...register('per_km')} />
              </Field>
              <div className="sm:col-span-2">
                <ImageField
                  bucket={BUCKETS.vehicles}
                  value={values.image || null}
                  onChange={(url) => setValue('image', url ?? '', { shouldDirty: true })}
                  label="صورة المركبة"
                  prefix="vehicle"
                />
              </div>
            </div>
          </Panel>

          <Panel
            title="أين تظهر المركبة؟"
            description="الإتاحة والإظهار تُدار من صفحة الخدمة. السعر: هذا الحقل يتقدّم على سعر الخدمة، وسعر الخدمة هو الافتراضي لكل مركباتها — لا يوجد سعر ثالث في التطبيق."
          >
            {data?.scopePages.length === 0 ? (
              <p className="m-0 text-xs text-muted">
                هذه المركبة ليست داخل أي نطاق بعد. أضفها من صفحة الخدمة.
              </p>
            ) : (
              <div className="grid gap-1.5 sm:grid-cols-2">
                {(data?.scopePages ?? []).map((scope) => (
                  <Link
                    key={scope.code}
                    href={`/services/detail?code=${encodeURIComponent(scope.cardCode)}`}
                    className="flex items-center justify-between gap-2 rounded-xl border border-line bg-surface2/50 px-3 py-2 text-[13px] hover:border-brand/60"
                  >
                    <span className="font-semibold text-ink">{scope.label}</span>
                    <span className="text-[11px] text-brand">إدارة الظهور والأسعار ←</span>
                  </Link>
                ))}
              </div>
            )}
            <p className="m-0 mt-2 text-[11px] text-muted">
              اذهب إلى صفحة الخدمة لإضافة المركبة أو إخفائها أو حذفها من نطاق، وتعديل سعرها بالساعة.
            </p>
          </Panel>
        </div>

        <aside className="flex flex-col gap-3">
          <Panel title="معاينة">
            <div className="overflow-hidden rounded-xl border border-line bg-surface2">
              <div className="grid h-28 place-items-center bg-[var(--surface-2)] text-3xl">
                {values.image ? (
                  // eslint-disable-next-line @next/next/no-img-element
                  <img src={values.image} alt={values.name || 'مركبة'} className="h-full w-full object-cover" />
                ) : (
                  '🚐'
                )}
              </div>
              <div className="p-3">
                <div className="text-sm font-bold text-ink">{values.name || 'اسم المركبة'}</div>
                <p className="m-0 mt-1 text-[11px] leading-relaxed text-muted">
                  {values.description || 'وصف المركبة كما يظهر في شاشة اختيار المركبة.'}
                </p>
                <div className="mt-2 flex flex-wrap gap-1 text-[10.5px] text-muted">
                  <span className="rounded-full bg-black/30 px-2 py-0.5">{values.seats} مقعد</span>
                  <span className="rounded-full bg-black/30 px-2 py-0.5">
                    {values.min_weight_kg}–{values.max_weight_kg} كجم
                  </span>
                  <span className="rounded-full bg-black/30 px-2 py-0.5">موديل {values.min_year} أو أحدث</span>
                </div>
              </div>
            </div>
          </Panel>
          <Panel title="حالة النموذج">
            <p className="m-0 text-xs text-muted">
              {isDirty ? 'توجد تغييرات غير محفوظة.' : 'لا تغييرات غير محفوظة.'}
            </p>
            <button type="submit" form="vehicle-form" className={cx(btnCls, 'mt-3 w-full')} disabled={saving}>
              {saving ? 'جارٍ الحفظ…' : 'حفظ المركبة'}
            </button>
          </Panel>
        </aside>
      </form>
    </>
  );
}

export default function VehicleEditPage() {
  return (
    <Suspense fallback={<Skeleton className="h-64" />}>
      <VehicleEditScreen />
    </Suspense>
  );
}
