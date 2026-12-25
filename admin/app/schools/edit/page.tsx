'use client';

import Link from 'next/link';
import { useRouter, useSearchParams } from 'next/navigation';
import { Suspense, useEffect, useState } from 'react';
import { useForm } from 'react-hook-form';
import { zodResolver } from '@hookform/resolvers/zod';
import { z } from 'zod';
import {
  BackLink,
  Badge,
  Field,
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
import { BUCKETS } from '@/lib/constants';
import { dateOnly, money } from '@/lib/format';
import { requireClient } from '@/lib/settings';
import { NOT_WRITTEN, wrote } from '@/lib/write';
import { useAsync } from '@/lib/use-async';

const schema = z.object({
  name: z.string().trim().min(2, 'اسم المدرسة مطلوب'),
  area: z.string().trim().min(2, 'المنطقة مطلوبة'),
  address: z.string().trim().min(3, 'العنوان مطلوب'),
  phone: z.string().trim(),
  logo_url: z.string(),
  lat: z.string().regex(/^-?\d{1,3}(\.\d+)?$/, 'خط عرض صحيح مثل 30.0444'),
  lng: z.string().regex(/^-?\d{1,3}(\.\d+)?$/, 'خط طول صحيح مثل 31.2357'),
  monthly_price: z.string().regex(/^\d{1,6}$/, 'رقم صحيح'),
  quarterly_price: z.string().regex(/^\d{1,6}$/, 'رقم صحيح'),
  annual_price: z.string().regex(/^\d{1,7}$/, 'رقم صحيح'),
  sibling_discount_second: z.string().regex(/^\d{1,2}$/, '٠–٩٩'),
  sibling_discount_third: z.string().regex(/^\d{1,2}$/, '٠–٩٩'),
  registration_fee: z.string().regex(/^\d{1,6}$/, 'رقم صحيح'),
  stages: z.string(),
  active: z.boolean(),
});

type SchoolForm = z.infer<typeof schema>;

const EMPTY: SchoolForm = {
  name: '',
  area: '',
  address: '',
  phone: '',
  logo_url: '',
  lat: '30.0444',
  lng: '31.2357',
  monthly_price: '900',
  quarterly_price: '2500',
  annual_price: '9000',
  sibling_discount_second: '10',
  sibling_discount_third: '15',
  registration_fee: '150',
  stages: 'ابتدائي, إعدادي, ثانوي',
  active: true,
};

type Route = { id: string; name: string; direction: string; seats: number; active: boolean };
type Student = { id: string; name: string; grade: string; active: boolean };
type Invoice = { id: string; period: string; total: number; status: string; due_date: string };

function SchoolEditScreen() {
  const router = useRouter();
  const params = useSearchParams();
  const toast = useToast();
  const id = params.get('id');
  const [saving, setSaving] = useState(false);

  const { data, loading, error, reload } = useAsync(async () => {
    if (!id) return { school: null, routes: [], students: [], invoices: [] };
    const sb = requireClient();
    const [school, routes, students, invoices] = await Promise.all([
      sb
        .from('schools')
        .select(
          'id, name, area, address, phone, logo_url, lat, lng, stages, active, monthly_price, quarterly_price, annual_price, sibling_discount_second, sibling_discount_third, registration_fee',
        )
        .eq('id', id)
        .maybeSingle(),
      sb.from('school_routes').select('id, name, direction, seats, active').eq('school_id', id),
      sb.from('students').select('id, name, grade, active').eq('school_id', id),
      sb.from('school_invoices').select('id, period, total, status, due_date').eq('school_id', id),
    ]);
    if (school.error) throw new Error(school.error.message);
    if (!school.data) throw new Error('لم تُعثر على المدرسة — ربما حُذفت.');
    return {
      school: school.data as Record<string, unknown>,
      routes: (routes.data ?? []) as Route[],
      students: (students.data ?? []) as Student[],
      invoices: (invoices.data ?? []) as Invoice[],
    };
  }, [id]);

  const {
    register,
    handleSubmit,
    reset,
    watch,
    setValue,
    formState: { errors, isDirty },
  } = useForm<SchoolForm>({ resolver: zodResolver(schema), defaultValues: EMPTY });

  useEffect(() => {
    const school = data?.school;
    if (!school) return;
    reset({
      name: String(school.name ?? ''),
      area: String(school.area ?? ''),
      address: String(school.address ?? ''),
      phone: String(school.phone ?? ''),
      logo_url: String(school.logo_url ?? ''),
      lat: String(school.lat ?? ''),
      lng: String(school.lng ?? ''),
      monthly_price: String(school.monthly_price ?? 0),
      quarterly_price: String(school.quarterly_price ?? 0),
      annual_price: String(school.annual_price ?? 0),
      sibling_discount_second: String(school.sibling_discount_second ?? 0),
      sibling_discount_third: String(school.sibling_discount_third ?? 0),
      registration_fee: String(school.registration_fee ?? 0),
      stages: Array.isArray(school.stages) ? (school.stages as string[]).join(', ') : '',
      active: Boolean(school.active),
    });
  }, [data, reset]);

  const values = watch();

  const save = handleSubmit(async (form) => {
    const sb = requireClient();
    setSaving(true);
    try {
      const stages = form.stages
        .split(',')
        .map((stage) => stage.trim())
        .filter(Boolean);
      const payload = {
        name: form.name.trim(),
        area: form.area.trim(),
        address: form.address.trim(),
        phone: form.phone.trim() || null,
        logo_url: form.logo_url || null,
        lat: Number(form.lat),
        lng: Number(form.lng),
        monthly_price: Number(form.monthly_price),
        quarterly_price: Number(form.quarterly_price),
        annual_price: Number(form.annual_price),
        sibling_discount_second: Number(form.sibling_discount_second),
        sibling_discount_third: Number(form.sibling_discount_third),
        registration_fee: Number(form.registration_fee),
        stages,
        active: form.active,
      };
      const result = id
        ? await sb.from('schools').update(payload).eq('id', id).select('id')
        : await sb.from('schools').insert(payload).select('id');
      if (result.error) throw new Error(result.error.message);
      if (!wrote(result.data)) throw new Error(NOT_WRITTEN);
      toast.success(id ? 'تم حفظ بيانات المدرسة' : `تمت إضافة «${payload.name}»`);
      reset(form);
      router.push('/schools');
    } catch (err) {
      toast.error(err instanceof Error ? err.message : 'تعذّر الحفظ');
    } finally {
      setSaving(false);
    }
  });

  const remove = async () => {
    if (!id) return;
    const sb = requireClient();
    if ((data?.students.length ?? 0) > 0 || (data?.routes.length ?? 0) > 0) {
      toast.error('لا يمكن الحذف: للمدرسة طلاب أو خطوط. أخفها بدل حذفها.');
      return;
    }
    const { data: written, error: deleteError } = await sb
      .from('schools')
      .delete()
      .eq('id', id)
      .select('id');
    if (deleteError) {
      toast.error(`تعذّر الحذف: ${deleteError.message}`);
      return;
    }
    if (!wrote(written)) {
      toast.error(`تعذّر الحذف: ${NOT_WRITTEN}`);
      return;
    }
    toast.success('تم حذف المدرسة');
    router.push('/schools');
  };

  if (loading) {
    return (
      <>
        <PageHeader title="تعديل المدرسة" />
        <Skeleton className="h-64" />
      </>
    );
  }

  if (error) {
    return (
      <>
        <PageHeader title="تعديل المدرسة" />
        <Panel>
          <p className="m-0 text-sm text-danger">{error}</p>
          <div className="mt-3 flex gap-2">
            <button type="button" className={ghostCls} onClick={reload}>
              إعادة المحاولة
            </button>
            <Link href="/schools" className={ghostCls}>
              العودة
            </Link>
          </div>
        </Panel>
      </>
    );
  }

  const pending = (data?.invoices ?? []).filter((invoice) => invoice.status !== 'paid');

  return (
    <>
      <div className="mb-2">
        <BackLink href="/schools" label="المدارس" />
      </div>
      <PageHeader
        title={id ? `تعديل: ${values.name || 'مدرسة'}` : 'إضافة مدرسة'}
        subtitle="الأسعار هنا هي المصدر الذي يقرأه تطبيق ولي الأمر عند حساب اشتراك النقل."
        actions={
          <>
            <button type="button" className={ghostCls} onClick={() => router.push('/schools')}>
              إلغاء
            </button>
            <button type="submit" form="school-form" className={btnCls} disabled={saving}>
              {saving ? 'جارٍ الحفظ…' : 'حفظ'}
            </button>
          </>
        }
      />

      <form id="school-form" onSubmit={save} className="flex flex-col gap-4">
        <div className="grid gap-4 lg:grid-cols-2">
          <Panel title="بيانات المدرسة">
            <div className="grid gap-3 sm:grid-cols-2">
              <Field label="اسم المدرسة *" error={errors.name?.message} className="sm:col-span-2">
                <input className={inputCls} {...register('name')} />
              </Field>
              <Field label="المنطقة *" error={errors.area?.message}>
                <input className={inputCls} {...register('area')} />
              </Field>
              <Field label="الهاتف" error={errors.phone?.message}>
                <input className={inputCls} dir="ltr" {...register('phone')} />
              </Field>
              <Field label="العنوان *" error={errors.address?.message} className="sm:col-span-2">
                <input className={inputCls} {...register('address')} />
              </Field>
              <Field label="خط العرض *" error={errors.lat?.message}>
                <input className={inputCls} dir="ltr" inputMode="decimal" {...register('lat')} />
              </Field>
              <Field label="خط الطول *" error={errors.lng?.message}>
                <input className={inputCls} dir="ltr" inputMode="decimal" {...register('lng')} />
              </Field>
              <Field label="المراحل" hint="مفصولة بفاصلة: ابتدائي, إعدادي, ثانوي" className="sm:col-span-2">
                <input className={inputCls} {...register('stages')} />
              </Field>
            </div>
          </Panel>

          <Panel title="الشعار والأسعار">
            <ImageField
              bucket={BUCKETS.schools}
              value={values.logo_url || null}
              onChange={(url) => setValue('logo_url', url ?? '', { shouldDirty: true })}
              label="شعار المدرسة"
              prefix="school"
            />
            <div className="mt-2 grid gap-3 sm:grid-cols-2">
              {(
                [
                  ['monthly_price', 'اشتراك شهري'],
                  ['quarterly_price', 'اشتراك ربع سنوي'],
                  ['annual_price', 'اشتراك سنوي'],
                  ['registration_fee', 'رسم التسجيل'],
                  ['sibling_discount_second', 'خصم الأخ الثاني (٪)'],
                  ['sibling_discount_third', 'خصم الأخ الثالث (٪)'],
                ] as const
              ).map(([key, label]) => (
                <Field key={key} label={label} error={errors[key]?.message}>
                  <input className={inputCls} dir="ltr" inputMode="numeric" {...register(key)} />
                </Field>
              ))}
            </div>
            <div className="mt-2">
              <Toggle
                checked={values.active}
                onChange={(next) => setValue('active', next, { shouldDirty: true })}
                label="ظاهرة في التطبيق"
                hint="عند الإغلاق لا يمكن لولي أمر جديد اختيارها."
              />
            </div>
          </Panel>
        </div>

        <Panel
          title="الخطوط والطلاب والفواتير"
          description="قراءة فقط — تُدار من تطبيق الكابتن وولي الأمر."
          actions={
            <Link href="/schools/subscriptions" className={ghostCls}>
              صفحة الاشتراكات
            </Link>
          }
        >
          {!id ? (
            <p className="m-0 text-xs text-muted">تُعرض الأقسام بعد حفظ المدرسة أول مرة.</p>
          ) : (
            <div className="grid gap-4 lg:grid-cols-3">
              <div>
                <h3 className="mb-1.5 text-sm font-bold text-ink">الخطوط ({(data?.routes ?? []).length})</h3>
                {(data?.routes ?? []).length === 0 ? (
                  <p className="m-0 text-xs text-muted">لا خطوط.</p>
                ) : (
                  <ul className="m-0 flex list-none flex-col gap-1 p-0 text-xs">
                    {(data?.routes ?? []).map((route) => (
                      <li key={route.id} className="flex items-center justify-between gap-2">
                        <span className="text-ink">{route.name}</span>
                        <span className="text-muted">
                          {route.seats} مقعد · {route.active ? 'نشط' : 'موقوف'}
                        </span>
                      </li>
                    ))}
                  </ul>
                )}
              </div>
              <div>
                <h3 className="mb-1.5 text-sm font-bold text-ink">الطلاب ({(data?.students ?? []).length})</h3>
                {(data?.students ?? []).length === 0 ? (
                  <p className="m-0 text-xs text-muted">لا طلاب.</p>
                ) : (
                  <ul className="m-0 flex list-none flex-col gap-1 p-0 text-xs">
                    {(data?.students ?? []).slice(0, 8).map((student) => (
                      <li key={student.id} className="flex items-center justify-between gap-2">
                        <span className="text-ink">{student.name}</span>
                        <span className="text-muted">{student.grade}</span>
                      </li>
                    ))}
                    {(data?.students ?? []).length > 8 ? (
                      <li className="text-muted">+{(data?.students ?? []).length - 8} آخرين</li>
                    ) : null}
                  </ul>
                )}
              </div>
              <div>
                <h3 className="mb-1.5 text-sm font-bold text-ink">فواتير معلّقة ({pending.length})</h3>
                {pending.length === 0 ? (
                  <p className="m-0 text-xs text-muted">لا فواتير معلّقة.</p>
                ) : (
                  <ul className="m-0 flex list-none flex-col gap-1 p-0 text-xs">
                    {pending.slice(0, 6).map((invoice) => (
                      <li key={invoice.id} className="flex items-center justify-between gap-2">
                        <span className="text-ink">{invoice.period}</span>
                        <span className="text-muted">
                          {money(invoice.total)} · {dateOnly(invoice.due_date)}
                        </span>
                      </li>
                    ))}
                  </ul>
                )}
              </div>
            </div>
          )}
        </Panel>

        {id ? (
          <Panel title="منطقة الخطر" description="الحذف مسموح فقط لمدرسة بلا طلاب أو خطوط.">
            <div className="flex flex-wrap items-center gap-2">
              <ConfirmButton
                label="حذف المدرسة"
                title="حذف المدرسة"
                message="سيُحذف ملف المدرسة وأسعارها. لا يمكن التراجع."
                onConfirm={remove}
              />
              {!values.active ? <Badge tone="warn">مخفية حاليًا</Badge> : null}
            </div>
          </Panel>
        ) : null}

        <div className="flex items-center gap-2">
          <button type="submit" className={btnCls} disabled={saving}>
            {saving ? 'جارٍ الحفظ…' : 'حفظ المدرسة'}
          </button>
          <span className={cx('text-xs', isDirty ? 'text-warn' : 'text-muted')}>
            {isDirty ? 'توجد تغييرات غير محفوظة' : 'لا تغييرات'}
          </span>
        </div>
      </form>
    </>
  );
}

export default function SchoolEditPage() {
  return (
    <Suspense fallback={<Skeleton className="h-64" />}>
      <SchoolEditScreen />
    </Suspense>
  );
}
