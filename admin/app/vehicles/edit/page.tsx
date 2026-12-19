'use client';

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
import { ConfirmButton } from '@/components/confirm';
import { ImageField } from '@/components/image-field';
import { useToast } from '@/components/toast';
import { BUCKETS } from '@/lib/constants';
import {
  allVehicles,
  cleanVariants,
  isRideScopeCode,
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
  description?: string;
  note?: string;
};
type Art = { image?: string; icon?: string };

const schema = z
  .object({
    name: z.string().trim().min(1, 'اسم المركبة مطلوب').max(30, '٣٠ حرفًا كحد أقصى'),
    seats: z.string().regex(/^\d{1,2}$/, 'عدد المقاعد من ١ إلى ٦٠'),
    min_weight_kg: z.string().regex(/^\d{1,5}$/, 'رقم صحيح'),
    max_weight_kg: z.string().regex(/^\d{1,5}$/, 'رقم صحيح'),
    description: z.string().max(200, 'الحد الأقصى ٢٠٠ حرف'),
    note: z.string().max(200, 'الحد الأقصى ٢٠٠ حرف'),
    image: z.string(),
  })
  .refine((values) => Number(values.min_weight_kg) <= Number(values.max_weight_kg), {
    path: ['max_weight_kg'],
    message: 'أقصى حمولة يجب ألا تقل عن أدناها',
  });

type VehicleForm = z.infer<typeof schema>;

const EMPTY: VehicleForm = {
  name: '',
  seats: '4',
  min_weight_kg: '1',
  max_weight_kg: '100',
  description: '',
  note: '',
  image: '',
};

function VehicleEditScreen() {
  const router = useRouter();
  const params = useSearchParams();
  const toast = useToast();
  const original = params.get('name') ?? params.get('key');
  const [selected, setSelected] = useState<string[]>([]);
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
      if (!detail.description && found.description) detail.description = found.description;
      if (!detail.note && found.note) detail.note = found.note;
    }
    const image = keys.map((entryKey) => settings.art[entryKey]?.image ?? '').find(Boolean) ?? '';
    return { options, match, scopes, detail, image };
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
    setSelected(data.scopes);
    reset({
      name: data.match?.name ?? '',
      seats: String(data.detail.seats ?? EMPTY.seats),
      min_weight_kg: String(data.detail.min_weight_kg ?? EMPTY.min_weight_kg),
      max_weight_kg: String(data.detail.max_weight_kg ?? EMPTY.max_weight_kg),
      description: data.detail.description ?? '',
      note: data.detail.note ?? '',
      image: data.image ?? '',
    });
  }, [data, reset]);

  const values = watch();

  const save = handleSubmit(async (form) => {
    if (selected.length === 0) {
      toast.error('اختر خدمة واحدة على الأقل لتظهر فيها المركبة.');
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
        description: form.description.trim() || undefined,
        note: form.note.trim() || undefined,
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

      for (const code of selected) {
        const key = `${code}:${newName}`;
        nextDetails[key] = { ...(nextDetails[key] ?? payload), ...payload };
        if (form.image) nextArt[key] = { ...(nextArt[key] ?? {}), image: form.image };
        nextOptions[key] = {
          visible: true,
          hourly_rate: currentOptions[key]?.hourly_rate ?? 0,
        };
      }
      if (newRideKey) {
        const key = `ride:${newRideKey}`;
        nextDetails[key] = { ...(nextDetails[key] ?? payload), ...payload };
        if (form.image) nextArt[key] = { ...(nextArt[key] ?? {}), image: form.image };
        nextOptions[key] = {
          visible: true,
          hourly_rate: currentOptions[key]?.hourly_rate ?? 0,
        };
      } else if (oldRideKey) {
        // Renamed or removed from the ride scopes: hide the booking-screen card.
        const key = `ride:${oldRideKey}`;
        nextOptions[key] = {
          visible: false,
          hourly_rate: currentOptions[key]?.hourly_rate ?? 0,
        };
      }

      await writeSetting('vehicle_options', nextOptions);
      await writeSetting('vehicle_details', nextDetails);
      await writeSetting('service_art', nextArt);
      toast.success(original ? `تم حفظ «${newName}»` : `تمت إضافة «${newName}»`);
      reset(form);
      router.push('/vehicles');
    } catch (err) {
      toast.error(err instanceof Error ? err.message : 'تعذّر الحفظ');
    } finally {
      setSaving(false);
    }
  });

  const remove = async () => {
    if (!original || !data?.match) return;
    const vehicle = data.match;
    const sb = requireClient();
    try {
      const { data: rows, error: readError } = await sb
        .from('service_types')
        .select('id, code, variants');
      if (readError) throw new Error(readError.message);
      const currentOptions = await readSetting<Record<string, VehicleOption>>('vehicle_options', {});
      const optionPatch: Record<string, VehicleOption> = {};
      const stripKeys: string[] = [];
      for (const row of (rows ?? []) as { id: string; code: string; variants: string[] | null }[]) {
        const current = row.variants ?? [];
        if (!current.some((name) => name.trim() === vehicle.name)) continue;
        if (isRideScopeCode(row.code)) {
          const rideKey = rideKeyForName(vehicle.name);
          if (rideKey) {
            optionPatch[`ride:${rideKey}`] = {
              visible: false,
              hourly_rate: currentOptions[`ride:${rideKey}`]?.hourly_rate ?? 0,
            };
          }
          const rowKey = `${row.code}:${vehicle.name}`;
          optionPatch[rowKey] = {
            visible: false,
            hourly_rate: currentOptions[rowKey]?.hourly_rate ?? 0,
          };
          continue;
        }
        const next = cleanVariants(current.filter((name) => name.trim() !== vehicle.name));
        const { error: updateError } = await sb
          .from('service_types')
          .update({ variants: next, updated_at: new Date().toISOString() })
          .eq('id', row.id);
        if (updateError) throw new Error(updateError.message);
        stripKeys.push(`${row.code}:${vehicle.name}`);
      }
      if (Object.keys(optionPatch).length > 0) {
        await writeSetting('vehicle_options', { ...currentOptions, ...optionPatch });
      }
      if (stripKeys.length > 0) {
        const strip = <T,>(map: Record<string, T>) =>
          Object.fromEntries(Object.entries(map).filter(([key]) => !stripKeys.includes(key)));
        await writeSetting('vehicle_details', strip(await readSetting('vehicle_details', {})));
        await writeSetting('service_art', strip(await readSetting('service_art', {})));
      }
      toast.success(`تم حذف «${vehicle.name}»`);
      router.push('/vehicles');
    } catch (err) {
      toast.error(err instanceof Error ? err.message : 'تعذّر الحذف');
    }
  };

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

  return (
    <>
      <div className="mb-2">
        <BackLink href="/vehicles" label="المركبات" />
      </div>
      <PageHeader
        title={original ? `تعديل: ${data?.match?.name ?? original}` : 'إضافة مركبة'}
        subtitle="اختر النطاقات التي تظهر فيها المركبة (داخل المدينة، خارج المدينة، الشحن…). الحفظ يحدّث التطبيق مباشرة."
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
              <Field label="الوصف" error={errors.description?.message} hint={`${values.description.length}/200`}>
                <textarea className={cx(inputCls, 'h-20')} maxLength={200} {...register('description')} />
              </Field>
              <Field label="ملاحظة للراكب" error={errors.note?.message} hint={`${values.note.length}/200`}>
                <textarea className={cx(inputCls, 'h-20')} maxLength={200} {...register('note')} />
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
            title="الإتاحة في النطاقات"
            description="كل نطاق هنا هو صف تسعير حقيقي يقرأه التطبيق. المركبة تظهر داخل النطاق المحدد فقط."
          >
            {options.length === 0 ? (
              <p className="m-0 text-xs text-muted">
                لا توجد نطاقات خدمات حقيقية بعد. أنشئ النطاقات من صفحة الخدمات أولًا.
              </p>
            ) : (
              <div className="grid gap-1.5 sm:grid-cols-2">
                {options.map((option) => {
                  const checked = selected.includes(option.code);
                  return (
                    <label
                      key={option.code}
                      className={cx(
                        'flex items-center gap-2 rounded-xl border px-3 py-2 text-[13px]',
                        checked ? 'border-brand/60 bg-brand/10' : 'border-line bg-surface2/50',
                      )}
                    >
                      <input
                        type="checkbox"
                        checked={checked}
                        onChange={(event) =>
                          setSelected((current) =>
                            event.target.checked
                              ? [...current, option.code]
                              : current.filter((code) => code !== option.code),
                          )
                        }
                      />
                      <span className="font-semibold text-ink">{option.label}</span>
                    </label>
                  );
                })}
              </div>
            )}
            <p className="m-0 mt-2 text-[11px] text-muted">
              المركبة متاحة الآن في {selected.length} نطاق. عند اختيار نطاق داخل أو خارج المدينة تتزامن
              المركبة مع شاشة حجز الركاب تلقائيًا.
            </p>
          </Panel>

          {original ? (
            <Panel title="منطقة الخطر">
              <ConfirmButton
                label="حذف المركبة"
                title={`حذف «${original}»`}
                message="ستُزال من النطاقات غير الخاصة بالركاب وتُخفى من شاشة الركاب."
                onConfirm={remove}
              />
            </Panel>
          ) : null}
        </div>

        <aside className="flex flex-col gap-3">
          <Panel title="معاينة">
            <div className="overflow-hidden rounded-xl border border-line bg-surface2">
              <div className="grid h-28 place-items-center bg-[#0d1626] text-3xl">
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
