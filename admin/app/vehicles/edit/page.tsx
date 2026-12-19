'use client';

import { useRouter, useSearchParams } from 'next/navigation';
import { Suspense, useEffect, useState } from 'react';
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
import { allVehicles, loadServiceTypes, loadSettingsBundle, type Vehicle } from '@/lib/catalogue';
import { readSetting, requireClient, writeSetting } from '@/lib/settings';
import { useAsync } from '@/lib/use-async';

type ServiceType = { id: string; code: string; name: string; variants: string[] | null; sort_order: number };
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
    const [services, settings] = await Promise.all([loadServiceTypes(), loadSettingsBundle()]);
    // Match by display name OR by the `ride:<key>` the ride screen uses, so the
    // motorbike (موتوسيكل) and the other ride vehicles open their real row.
    // `?name=` may match more than one row (فان exists in several services).
    // An exact key wins; otherwise the form covers every service that lists
    // that name, so saving keeps the other rows untouched.
    const all = allVehicles(services, settings);
    const byKey = all.find((vehicle) => vehicle.key === original) ?? null;
    const byName = all.filter((vehicle) => vehicle.name === original);
    const match = byKey ?? byName[0] ?? null;
    // Every service that lists the name, so the checkboxes reflect the row(s).
    // A merged vehicle (e.g. فان) keeps the ride key but also belongs to the
    // shared services that list its name.
    const scopes = match
      ? services
          .filter((service) => (service.variants ?? []).some((item) => item.trim() === match.name))
          .map((service) => service.code)
      : [];
    const key = match?.key ?? (scopes.length > 0 ? `${scopes[0]}:${original ?? ''}` : '');
    const keys = match
      ? [key, ...match.services.map((service) => `${service.code}:${match.name}`)].filter(Boolean)
      : key
        ? [key]
        : [];
    const detail: VehicleDetail = {};
    for (const entryKey of keys) {
      const found = settings.details[entryKey] ?? {};
      if (detail.seats == null && found.seats != null) detail.seats = found.seats;
      if (detail.min_weight_kg == null && found.min_weight_kg != null) detail.min_weight_kg = found.min_weight_kg;
      if (detail.max_weight_kg == null && found.max_weight_kg != null) detail.max_weight_kg = found.max_weight_kg;
      if (!detail.description && found.description) detail.description = found.description;
      if (!detail.note && found.note) detail.note = found.note;
    }
    const image = keys.map((entryKey) => settings.art[entryKey]?.image ?? '').find(Boolean) ?? '';
    return {
      services,
      scopes,
      vehicle: match,
      detail,
      image,
      key,
    };
  }, [original]);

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
      name: original ?? '',
      seats: String(data.detail.seats ?? EMPTY.seats),
      min_weight_kg: String(data.detail.min_weight_kg ?? EMPTY.min_weight_kg),
      max_weight_kg: String(data.detail.max_weight_kg ?? EMPTY.max_weight_kg),
      description: data.detail.description ?? '',
      note: data.detail.note ?? '',
      image: data.image ?? '',
    });
  }, [data, original, reset]);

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
      const services = (rows ?? []) as { id: string; code: string; variants: string[] | null }[];
      const newName = form.name.trim();
      const oldName = original ?? '';

      for (const service of services) {
        const current = service.variants ?? [];
        const withoutOld = oldName ? current.filter((name) => name !== oldName) : [...current];
        const shouldInclude = selected.includes(service.code);
        const next = shouldInclude && !withoutOld.includes(newName) ? [...withoutOld, newName] : withoutOld;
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
      const payload: VehicleDetail = {
        seats: Number(form.seats),
        min_weight_kg: Number(form.min_weight_kg),
        max_weight_kg: Number(form.max_weight_kg),
        description: form.description.trim() || undefined,
        note: form.note.trim() || undefined,
      };

      // When editing an existing ride vehicle the key must not change: the app
      // looks it up as `ride:scooter`, not `ride:<new name>`.
      const existingKey = data?.vehicle?.key ?? null;
      const isRideKey = existingKey?.startsWith('ride:') ?? false;

      const nextDetails: Record<string, VehicleDetail> = {};
      for (const [key, value] of Object.entries(details)) {
        const isOld = existingKey ? key === existingKey : oldName ? key.endsWith(`:${oldName}`) : false;
        if (isOld) continue;
        nextDetails[key] = value;
      }
      const nextArt: Record<string, Art> = {};
      for (const [key, value] of Object.entries(art)) {
        const isOld = existingKey ? key === existingKey : oldName ? key.endsWith(`:${oldName}`) : false;
        if (isOld) continue;
        nextArt[key] = value;
      }
      for (const code of selected) {
        const key = isRideKey && code === 'ride' ? existingKey! : `${code}:${newName}`;
        nextDetails[key] = { ...(nextDetails[key] ?? {}), ...payload };
        if (form.image) {
          nextArt[key] = { ...(nextArt[key] ?? {}), image: form.image };
        }
      }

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
    if (!original) return;
    const sb = requireClient();
    try {
      const { data: rows, error: readError } = await sb.from('service_types').select('id, variants');
      if (readError) throw new Error(readError.message);
      for (const row of (rows ?? []) as { id: string; variants: string[] | null }[]) {
        const current = row.variants ?? [];
        if (!current.includes(original)) continue;
        const { error: updateError } = await sb
          .from('service_types')
          .update({ variants: current.filter((name) => name !== original), updated_at: new Date().toISOString() })
          .eq('id', row.id);
        if (updateError) throw new Error(updateError.message);
      }
      const strip = <T,>(map: Record<string, T>) => {
        const key = data?.vehicle?.key ?? null;
        const keep = key ?? null;
        return Object.fromEntries(
          Object.entries(map).filter(([entryKey]) =>
            keep ? entryKey !== keep : !entryKey.endsWith(`:${original ?? ''}`),
          ),
        );
      };
      await writeSetting('vehicle_details', strip(await readSetting('vehicle_details', {})));
      await writeSetting('service_art', strip(await readSetting('service_art', {})));
      toast.success(`تم حذف «${original}»`);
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

  const services = data?.services ?? [];

  return (
    <>
      <div className="mb-2">
        <BackLink href="/vehicles" label="المركبات" />
      </div>
      <PageHeader
        title={original ? `تعديل: ${original}` : 'إضافة مركبة'}
        subtitle="المركبة تظهر للراكب داخل الخدمات المحددة أدناه، بنفس الصورة والمواصفات."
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
              <Field label="اسم المركبة *" error={errors.name?.message} hint="مثال: فان، ربع نقل، ملاكي">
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
            title="الإتاحة داخل الخدمات"
            description="كل خدمة تُفعّلها تضيف المركبة إلى قائمة variants التي يقرأها التطبيق."
          >
            <div className="grid gap-1.5 sm:grid-cols-2">
              {services.map((service) => {
                const checked = selected.includes(service.code);
                const hasVariants = (service.variants ?? []).length > 0;
                return (
                  <label
                    key={service.code}
                    className={cx(
                      'flex items-center gap-2 rounded-xl border px-3 py-2 text-[13px]',
                      checked ? 'border-brand/60 bg-brand/10' : 'border-line bg-surface2/50',
                      !hasVariants && 'opacity-60',
                    )}
                  >
                    <input
                      type="checkbox"
                      checked={checked}
                      disabled={!hasVariants}
                      onChange={(event) =>
                        setSelected((current) =>
                          event.target.checked
                            ? [...current, service.code]
                            : current.filter((code) => code !== service.code),
                        )
                      }
                    />
                    <span className="font-semibold text-ink">{service.name}</span>
                    <span className="font-mono text-[10px] text-muted">{service.code}</span>
                    {!hasVariants ? <span className="text-[10px] text-muted">(خدمة بلا أنواع)</span> : null}
                  </label>
                );
              })}
            </div>
            <p className="m-0 mt-2 text-[11px] text-muted">
              المركبة متاحة الآن في {selected.length} خدمة. الخدمات التي لا تقبل أنواعًا (مثل طازة) تُدار من صفحة
              الخدمات.
            </p>
          </Panel>

          {original ? (
            <Panel title="منطقة الخطر">
              <ConfirmButton
                label="حذف المركبة"
                title={`حذف «${original}»`}
                message="ستُزال من كل الخدمات وستُحذف مواصفاتها وصورتها."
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
