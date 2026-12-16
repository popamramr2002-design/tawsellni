'use client';

import Link from 'next/link';
import { useRouter, useSearchParams } from 'next/navigation';
import { Suspense, useEffect, useState } from 'react';
import { useForm } from 'react-hook-form';
import { zodResolver } from '@hookform/resolvers/zod';
import { z } from 'zod';
import {
  BackLink,
  Field,
  Modal,
  PageHeader,
  Panel,
  Skeleton,
  Toggle,
  btnCls,
  cx,
  ghostCls,
  inputCls,
} from '@/components/kit';
import { ConfirmButton } from '@/components/confirm';
import { ImageField } from '@/components/image-field';
import { useToast } from '@/components/toast';
import {
  BUCKETS,
  CATEGORY_OPTIONS,
  PRICING_OPTIONS,
  PROVIDER_OPTIONS,
  REQUESTER_OPTIONS,
  SERVICE_ICONS,
  labelOf,
} from '@/lib/constants';
import { requireClient } from '@/lib/settings';
import { useAsync } from '@/lib/use-async';

export type ServiceForm = {
  code: string;
  name_ar: string;
  name_en: string;
  icon: string;
  image_url: string;
  image_position: string;
  description: string;
  category: string;
  provider_type: string;
  requester_type: string;
  pricing_model: string;
  requires_tracking: boolean;
  requires_approval: boolean;
  color_theme: string;
  sort_order: string;
  active: boolean;
};

const schema = z.object({
  code: z
    .string()
    .trim()
    .regex(/^[a-z0-9_]{2,30}$/, 'حروف إنجليزية صغيرة وأرقام و _ فقط (٢–٣٠ حرفًا)'),
  name_ar: z.string().trim().min(2, 'الاسم العربي مطلوب (حرفان على الأقل)'),
  name_en: z.string().trim().min(2, 'الاسم الإنجليزي مطلوب'),
  icon: z.string().min(1, 'اختر أيقونة'),
  image_url: z.string(),
  image_position: z.string(),
  description: z.string().max(500, 'الحد الأقصى ٥٠٠ حرف'),
  category: z.string().min(1),
  provider_type: z.string().min(1),
  requester_type: z.string().min(1),
  pricing_model: z.string().min(1),
  requires_tracking: z.boolean(),
  requires_approval: z.boolean(),
  color_theme: z.string().regex(/^#[0-9A-Fa-f]{6}$/, 'صيغة HEX مثل #FF6B35'),
  sort_order: z.string().regex(/^\d{1,3}$/, 'رقم من ٠ إلى ٩٩٩'),
  active: z.boolean(),
});

const EMPTY: ServiceForm = {
  code: '',
  name_ar: '',
  name_en: '',
  icon: 'grid_view',
  image_url: '',
  image_position: 'background',
  description: '',
  category: 'mobility',
  provider_type: 'captain',
  requester_type: 'rider',
  pricing_model: 'distance',
  requires_tracking: true,
  requires_approval: false,
  color_theme: '#FF6B35',
  sort_order: '10',
  active: true,
};

const toForm = (row: Record<string, unknown>): ServiceForm => ({
  code: String(row.code ?? ''),
  name_ar: String(row.name_ar ?? ''),
  name_en: String(row.name_en ?? ''),
  icon: String(row.icon ?? 'grid_view'),
  image_url: String(row.image_url ?? ''),
  image_position: String(row.image_position ?? 'background'),
  description: String(row.description ?? ''),
  category: String(row.category ?? 'mobility'),
  provider_type: String(row.provider_type ?? 'captain'),
  requester_type: String(row.requester_type ?? 'rider'),
  pricing_model: String(row.pricing_model ?? 'distance'),
  requires_tracking: Boolean(row.requires_tracking),
  requires_approval: Boolean(row.requires_approval),
  color_theme: String(row.color_theme ?? '#FF6B35'),
  sort_order: String(row.sort_order ?? 10),
  active: Boolean(row.active),
});

function ServiceEditScreen() {
  const router = useRouter();
  const params = useSearchParams();
  const toast = useToast();
  const id = params.get('id');
  const [pickerOpen, setPickerOpen] = useState(false);
  const [saving, setSaving] = useState(false);

  const {
    register,
    handleSubmit,
    reset,
    watch,
    setValue,
    setError,
    formState: { errors, isDirty },
  } = useForm<ServiceForm>({ resolver: zodResolver(schema), defaultValues: EMPTY, mode: 'onBlur' });

  const { data, loading, error, reload } = useAsync<Record<string, unknown> | null>(
    async () => {
      if (!id) return null;
      const sb = requireClient();
      const { data: row, error: readError } = await sb
      .from('services')
      .select(
        'id, code, name_ar, name_en, icon, image_url, image_position, description, category, provider_type, requester_type, pricing_model, requires_tracking, requires_approval, color_theme, sort_order, active',
      )
      .eq('id', id)
      .maybeSingle();
      if (readError) throw new Error(readError.message);
      if (!row) throw new Error('لم تُعثر على الخدمة — ربما حُذفت.');
      return row as Record<string, unknown>;
    },
    [id],
  );

  useEffect(() => {
    if (data) reset(toForm(data));
  }, [data, reset]);

  useEffect(() => {
    if (!isDirty) return undefined;
    const warn = (event: BeforeUnloadEvent) => {
      event.preventDefault();
      event.returnValue = '';
    };
    window.addEventListener('beforeunload', warn);
    return () => window.removeEventListener('beforeunload', warn);
  }, [isDirty]);

  const values = watch();

  const save = handleSubmit(async (form) => {
    const sb = requireClient();
    setSaving(true);
    try {
      const duplicate = await sb
        .from('services')
        .select('id')
        .eq('name_ar', form.name_ar)
        .limit(5);
      if (duplicate.error) throw new Error(duplicate.error.message);
      const clash = (duplicate.data ?? []).find((row) => (row as { id: string }).id !== id);
      if (clash) {
        setError('name_ar', { message: 'هذا الاسم العربي مستخدم بخدمة أخرى.' });
        return;
      }

      const payload = {
        code: form.code.trim(),
        name_ar: form.name_ar.trim(),
        name_en: form.name_en.trim(),
        icon: form.icon,
        image_url: form.image_url || null,
        image_position: form.image_position || 'background',
        description: form.description.trim() || null,
        category: form.category,
        provider_type: form.provider_type,
        requester_type: form.requester_type,
        pricing_model: form.pricing_model,
        requires_tracking: form.requires_tracking,
        requires_approval: form.requires_approval,
        color_theme: form.color_theme.toUpperCase(),
        sort_order: Number(form.sort_order),
        active: form.active,
        updated_at: new Date().toISOString(),
      };

      const result = id
        ? await sb.from('services').update(payload).eq('id', id)
        : await sb.from('services').insert(payload);
      if (result.error) throw new Error(result.error.message);

      toast.success(id ? 'تم حفظ التعديلات' : `تمت إضافة «${payload.name_ar}»`);
      reset(form);
      router.push('/services');
    } catch (err) {
      toast.error(err instanceof Error ? err.message : 'تعذّر الحفظ');
    } finally {
      setSaving(false);
    }
  });

  const remove = async () => {
    if (!id) return;
    const sb = requireClient();
    const { error: deleteError } = await sb.from('services').delete().eq('id', id);
    if (deleteError) {
      toast.error(`تعذّر الحذف: ${deleteError.message}`);
      return;
    }
    toast.success('تم حذف الخدمة');
    router.push('/services');
  };

  if (loading) {
    return (
      <>
        <PageHeader title="تعديل الخدمة" />
        <div className="flex flex-col gap-3">
          <Skeleton className="h-8 w-40" />
          <Skeleton className="h-40" />
          <Skeleton className="h-40" />
        </div>
      </>
    );
  }

  if (error) {
    return (
      <>
        <PageHeader title="تعديل الخدمة" />
        <Panel>
          <p className="m-0 text-sm text-danger">{error}</p>
          <div className="mt-3 flex gap-2">
            <button type="button" className={ghostCls} onClick={reload}>
              إعادة المحاولة
            </button>
            <Link href="/services" className={ghostCls}>
              العودة للقائمة
            </Link>
          </div>
        </Panel>
      </>
    );
  }

  return (
    <>
      <div className="mb-2">
        <BackLink href="/services" label="الخدمات" />
      </div>
      <PageHeader
        title={id ? `تعديل: ${values.name_ar || 'خدمة'}` : 'إضافة خدمة'}
        subtitle="كل ما تحفظه هنا يقرأه تطبيق الراكب من جدول services عند التشغيل التالي."
        actions={
          <>
            <button type="button" className={ghostCls} onClick={() => router.push('/services')}>
              إلغاء
            </button>
            <button type="submit" form="service-form" className={btnCls} disabled={saving}>
              {saving ? 'جارٍ الحفظ…' : 'حفظ'}
            </button>
          </>
        }
      />

      <form id="service-form" onSubmit={save} noValidate className="grid gap-4 lg:grid-cols-[1fr_320px]">
        <div className="flex flex-col gap-4">
          <Panel title="الأساسيات">
            <div className="grid gap-3 sm:grid-cols-2">
              <Field label="الاسم العربي *" error={errors.name_ar?.message}>
                <input className={inputCls} {...register('name_ar')} placeholder="مشوار" />
              </Field>
              <Field label="الاسم الإنجليزي *" error={errors.name_en?.message}>
                <input className={inputCls} dir="ltr" {...register('name_en')} placeholder="Ride" />
              </Field>
              <Field label="الكود (مفتاح ثابت)" hint="لا يتغيّر بعد الإنشاء لأنه مفتاح التطبيق." error={errors.code?.message}>
                <input className={inputCls} dir="ltr" {...register('code')} placeholder="ride" />
              </Field>
              <Field label="الوصف" hint={`${values.description.length}/500 حرف`} error={errors.description?.message}>
                <textarea
                  className={cx(inputCls, 'h-20 resize-y')}
                  maxLength={500}
                  {...register('description')}
                  placeholder="يظهر تحت اسم الخدمة في التطبيق"
                />
              </Field>
            </div>
          </Panel>

          <Panel title="التصنيف والأدوار">
            <div className="grid gap-3 sm:grid-cols-2">
              <Field label="التصنيف" error={errors.category?.message}>
                <select className={inputCls} {...register('category')}>
                  {CATEGORY_OPTIONS.map((option) => (
                    <option key={option.value} value={option.value}>
                      {option.label}
                    </option>
                  ))}
                </select>
              </Field>
              <Field label="مقدّم الخدمة" error={errors.provider_type?.message}>
                <select className={inputCls} {...register('provider_type')}>
                  {PROVIDER_OPTIONS.map((option) => (
                    <option key={option.value} value={option.value}>
                      {option.label}
                    </option>
                  ))}
                </select>
              </Field>
              <Field label="طالب الخدمة" error={errors.requester_type?.message}>
                <select className={inputCls} {...register('requester_type')}>
                  {REQUESTER_OPTIONS.map((option) => (
                    <option key={option.value} value={option.value}>
                      {option.label}
                    </option>
                  ))}
                </select>
              </Field>
              <Field label="نموذج التسعير" error={errors.pricing_model?.message}>
                <select className={inputCls} {...register('pricing_model')}>
                  {PRICING_OPTIONS.map((option) => (
                    <option key={option.value} value={option.value}>
                      {option.label}
                    </option>
                  ))}
                </select>
              </Field>
            </div>
          </Panel>

          <Panel title="المظهر">
            <div className="grid gap-3 sm:grid-cols-2">
              <Field label="الأيقونة *" error={errors.icon?.message}>
                <div className="flex items-center gap-2">
                  <span className="grid h-10 w-10 flex-none place-items-center rounded-lg border border-line bg-[#0d1626] text-lg">
                    {values.icon.length <= 2 ? values.icon : '🧩'}
                  </span>
                  <input className={inputCls} dir="ltr" {...register('icon')} />
                  <button type="button" className={ghostCls} onClick={() => setPickerOpen(true)}>
                    اختيار
                  </button>
                </div>
              </Field>
              <Field label="لون الخدمة" error={errors.color_theme?.message}>
                <div className="flex items-center gap-2">
                  <input type="color" className="h-10 w-14 rounded-lg border border-line" {...register('color_theme')} />
                  <input className={cx(inputCls, 'font-mono')} dir="ltr" {...register('color_theme')} />
                </div>
              </Field>
              <div className="sm:col-span-2">
                <ImageField
                  bucket={BUCKETS.services}
                  value={values.image_url || null}
                  onChange={(url) => setValue('image_url', url ?? '', { shouldDirty: true })}
                  label="صورة الخدمة (image_url)"
                  prefix="service"
                />
              </div>
              <Field label="موقع الصورة في البطاقة" error={errors.image_position?.message}>
                <select className={inputCls} {...register('image_position')}>
                  <option value="background">خلفية (Overlay)</option>
                  <option value="top">أعلى</option>
                  <option value="left">يسار</option>
                  <option value="right">يمين</option>
                  <option value="none">بدون صورة</option>
                </select>
              </Field>
            </div>
          </Panel>

          <Panel title="السلوك والترتيب">
            <div className="grid gap-2 sm:grid-cols-2">
              <Toggle
                checked={values.requires_tracking}
                onChange={(next) => setValue('requires_tracking', next, { shouldDirty: true })}
                label="يتطلّب تتبّعًا"
                hint="يُظهر خريطة التتبّع المباشر في التطبيق."
              />
              <Toggle
                checked={values.requires_approval}
                onChange={(next) => setValue('requires_approval', next, { shouldDirty: true })}
                label="يتطلّب موافقة"
                hint="الطلب ينتظر اعتماد الإدارة قبل التوزيع."
              />
              <Toggle
                checked={values.active}
                onChange={(next) => setValue('active', next, { shouldDirty: true })}
                label="ظاهرة في التطبيق"
                hint="عند الإغلاق تُخفى الخدمة دون حذفها."
              />
              <Field label="ترتيب الظهور" error={errors.sort_order?.message}>
                <input className={inputCls} dir="ltr" inputMode="numeric" {...register('sort_order')} />
              </Field>
            </div>
          </Panel>

          {id ? (
            <Panel title="منطقة الخطر" description="الحذف نهائي. للإخفاء استخدم مفتاح «ظاهرة في التطبيق».">
              <ConfirmButton
                label="حذف الخدمة"
                title="حذف الخدمة نهائيًا"
                message="سيُحذف الصف من جدول services. الخدمات المستخدمة في طلبات سابقة يُفضّل إخفاؤها."
                disabled={values.active}
                onConfirm={remove}
              />
              {values.active ? (
                <p className="m-0 mt-2 text-[11px] text-muted">أوقف «ظاهرة في التطبيق» أولًا لتتمكّن من الحذف.</p>
              ) : null}
            </Panel>
          ) : null}
        </div>

        <aside className="flex flex-col gap-3">
          <Panel title="معاينة في التطبيق" description="شكل البطاقة في الشاشة الرئيسية.">
            <div
              className="rounded-xl border p-3"
              style={{ borderColor: values.color_theme, backgroundColor: `${values.color_theme}18` }}
            >
              <div className="flex items-center gap-2">
                <span
                  className="grid h-10 w-10 place-items-center rounded-lg text-lg"
                  style={{ backgroundColor: `${values.color_theme}33`, color: values.color_theme }}
                  aria-hidden
                >
                  {values.icon.length <= 2 ? values.icon : '🧩'}
                </span>
                <div>
                  <div className="text-sm font-bold text-ink">{values.name_ar || 'اسم الخدمة'}</div>
                  <div className="text-[11px] text-muted">{values.name_en || 'Service name'}</div>
                </div>
              </div>
              <p className="m-0 mt-2 text-[11.5px] leading-relaxed text-muted">
                {values.description || 'وصف مختصر يظهر للراكب تحت الاسم.'}
              </p>
              <div className="mt-2 flex flex-wrap gap-1.5 text-[10.5px] text-muted">
                <span className="rounded-full bg-black/25 px-2 py-0.5">{labelOf(CATEGORY_OPTIONS, values.category)}</span>
                <span className="rounded-full bg-black/25 px-2 py-0.5">{labelOf(PRICING_OPTIONS, values.pricing_model)}</span>
                <span className="rounded-full bg-black/25 px-2 py-0.5">{labelOf(PROVIDER_OPTIONS, values.provider_type)}</span>
                {values.requires_tracking ? <span className="rounded-full bg-black/25 px-2 py-0.5">تتبّع</span> : null}
                {!values.active ? <span className="rounded-full bg-black/25 px-2 py-0.5">مخفية</span> : null}
              </div>
            </div>
          </Panel>
          <Panel title="حالة النموذج">
            <p className="m-0 text-xs text-muted">
              {isDirty ? 'توجد تغييرات غير محفوظة — ستُحذّر عند مغادرة الصفحة.' : 'لا تغييرات غير محفوظة.'}
            </p>
            <button type="submit" form="service-form" className={cx(btnCls, 'mt-3 w-full')} disabled={saving}>
              {saving ? 'جارٍ الحفظ…' : 'حفظ الخدمة'}
            </button>
          </Panel>
        </aside>
      </form>

      <Modal open={pickerOpen} title="اختيار أيقونة" onClose={() => setPickerOpen(false)} width="max-w-xl">
        <div className="grid grid-cols-6 gap-1.5">
          {SERVICE_ICONS.map((icon) => (
            <button
              key={icon.value}
              type="button"
              title={icon.label}
              aria-label={icon.label}
              onClick={() => {
                setValue('icon', icon.value, { shouldDirty: true });
                setPickerOpen(false);
              }}
              className={cx(
                'grid h-10 place-items-center rounded-lg border text-lg transition',
                values.icon === icon.value ? 'border-brand bg-brand/15' : 'border-line hover:border-brand/50',
              )}
            >
              {icon.value.length <= 2 ? icon.value : '🧩'}
            </button>
          ))}
        </div>
        <p className="m-0 mt-3 text-[11px] text-muted">
          الأيقونات النصية (Material) هي ما يستخدمه التطبيق حاليًا؛ الإيموجي يعمل أيضًا كأيقونة بديلة.
        </p>
      </Modal>
    </>
  );
}

export default function ServiceEditPage() {
  return (
    <Suspense fallback={<Skeleton className="h-64" />}>
      <ServiceEditScreen />
    </Suspense>
  );
}
