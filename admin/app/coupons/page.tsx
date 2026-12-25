'use client';

import { useMemo, useState } from 'react';
import { useForm } from 'react-hook-form';
import { zodResolver } from '@hookform/resolvers/zod';
import { z } from 'zod';
import {
  Badge,
  EmptyState,
  ErrorState,
  Field,
  Modal,
  NotWired,
  PageHeader,
  Panel,
  SkeletonTable,
  Tabs,
  Toggle,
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
import { dateOnly, errorText, money, toLocalInput, fromLocalInput } from '@/lib/format';
import { requireClient } from '@/lib/settings';
import { NOT_WRITTEN, wrote } from '@/lib/write';
import { useAsync } from '@/lib/use-async';
import { useServiceNames } from '@/lib/order-kinds';

type Coupon = {
  id: string;
  code: string;
  percent_off: number;
  amount_off: number;
  min_order: number;
  active: boolean;
  expires_at: string | null;
  created_at: string;
  uses: number;
  saved: number;
  usage_limit: number | null;
  applicable_to: string;
};

/**
 * The services that actually apply a promo code at checkout. Only طازة calls
 * `validate_promo` today, so offering مشاوير / شحن / مدرسة here produced a code
 * that was refused with «الكود لا ينطبق على هذه الخدمة». Add a service here when
 * its checkout starts sending the code.
 */
/**
 * The services a coupon can apply to, named by their rows.
 *
 * «طازة» used to be typed here; a second service would have meant editing this
 * file, and a renamed one would have left the old word on the screen.
 */

const schema = z
  .object({
    code: z.string().trim().regex(/^[A-Za-z0-9_-]{3,24}$/, '٣–٢٤ حرفًا إنجليزيًا أو رقمًا'),
    discount_type: z.enum(['percent', 'fixed']),
    value: z.string().regex(/^\d{1,6}(\.\d{1,2})?$/, 'رقم موجب (حتى منزلتين عشريتين)'),
    min_order: z.string().regex(/^\d{1,6}$/, 'رقم صحيح'),
    usage_limit: z.string().regex(/^\d{0,4}$/, 'عدد صحيح أو اتركه فارغًا'),
    applicable_to: z.enum(['all', 'grocery']),
    valid_until: z.string(),
    active: z.boolean(),
  })
  .refine((values) => Number(values.value) > 0, { path: ['value'], message: 'قيمة الخصم يجب أن تكون أكبر من صفر' })
  .refine((values) => values.discount_type !== 'percent' || Number(values.value) <= 100, {
    path: ['value'],
    message: 'نسبة الخصم لا تتجاوز ١٠٠٪',
  });

type CouponForm = z.infer<typeof schema>;

const EMPTY: CouponForm = {
  code: '',
  discount_type: 'percent',
  value: '10',
  min_order: '0',
  usage_limit: '',
  applicable_to: 'all',
  valid_until: '',
  active: true,
};

const randomCode = (): string => {
  const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  let out = 'TWSL';
  for (let i = 0; i < 5; i += 1) out += alphabet[Math.floor(Math.random() * alphabet.length)];
  return out;
};

const loadCoupons = async (): Promise<Coupon[]> => {
  const sb = requireClient();
  const [codes, orders] = await Promise.all([
    sb.from('promo_codes').select('id, code, percent_off, amount_off, min_order, active, expires_at, created_at, usage_limit, applicable_to').order('created_at', { ascending: false }),
    sb.from('grocery_orders').select('coupon_code, discount').not('coupon_code', 'is', null),
  ]);
  if (codes.error) throw new Error(`تعذّر تحميل الكوبونات: ${codes.error.message}`);
  const usage = new Map<string, { uses: number; saved: number }>();
  for (const order of (orders.data ?? []) as { coupon_code: string; discount: number | null }[]) {
    if (!order.coupon_code) continue;
    const key = order.coupon_code.toUpperCase();
    const current = usage.get(key) ?? { uses: 0, saved: 0 };
    usage.set(key, { uses: current.uses + 1, saved: current.saved + Number(order.discount ?? 0) });
  }
  return ((codes.data ?? []) as Record<string, unknown>[]).map((row) => {
    const code = String(row.code);
    return {
      id: String(row.id),
      code,
      percent_off: Number(row.percent_off ?? 0),
      amount_off: Number(row.amount_off ?? 0),
      min_order: Number(row.min_order ?? 0),
      active: Boolean(row.active),
      expires_at: (row.expires_at as string) ?? null,
      created_at: String(row.created_at ?? ''),
      uses: usage.get(code.toUpperCase())?.uses ?? 0,
      saved: usage.get(code.toUpperCase())?.saved ?? 0,
      usage_limit: row.usage_limit == null ? null : Number(row.usage_limit),
      applicable_to: String(row.applicable_to ?? 'all'),
    };
  });
};

const isExpired = (coupon: Coupon): boolean =>
  Boolean(coupon.expires_at && new Date(coupon.expires_at).getTime() < Date.now());

export default function CouponsPage() {
  const toast = useToast();
  const [tab, setTab] = useState<'active' | 'used' | 'expired'>('active');
  const [editor, setEditor] = useState<{ id: string | null } | null>(null);
  const [saving, setSaving] = useState(false);
  const { data, loading, error, reload } = useAsync(loadCoupons, []);
  const serviceNames = useServiceNames();
  const applicableOptions = [
    { value: 'all', label: 'كل الخدمات' },
    ...Object.entries(serviceNames).map(([value, label]) => ({ value, label })),
  ];

  const coupons = useMemo(() => data ?? [], [data]);

  const groups = useMemo(
    () => ({
      active: coupons.filter((coupon) => coupon.active && !isExpired(coupon) && coupon.uses === 0),
      used: coupons.filter((coupon) => coupon.uses > 0),
      expired: coupons.filter((coupon) => isExpired(coupon)),
    }),
    [coupons],
  );

  const visible = groups[tab] ?? [];
  const editing = editor?.id ? coupons.find((coupon) => coupon.id === editor.id) ?? null : null;

  const {
    register,
    handleSubmit,
    reset,
    watch,
    setValue,
    formState: { errors },
  } = useForm<CouponForm>({ resolver: zodResolver(schema), defaultValues: EMPTY });

  const values = watch();

  const openEditor = (coupon: Coupon | null) => {
    if (coupon) {
      reset({
        code: coupon.code,
        discount_type: coupon.percent_off > 0 ? 'percent' : 'fixed',
        value: String(coupon.percent_off > 0 ? coupon.percent_off : coupon.amount_off),
        min_order: String(coupon.min_order),
        usage_limit: coupon.usage_limit == null ? '' : String(coupon.usage_limit),
        applicable_to: (coupon.applicable_to as CouponForm['applicable_to']) ?? 'all',
        valid_until: coupon.expires_at ? toLocalInput(coupon.expires_at) : '',
        active: coupon.active,
      });
      setEditor({ id: coupon.id });
    } else {
      reset({ ...EMPTY, code: randomCode() });
      setEditor({ id: null });
    }
  };

  const save = handleSubmit(async (form) => {
    const sb = requireClient();
    setSaving(true);
    try {
      const payload = {
        code: form.code.trim().toUpperCase(),
        percent_off: form.discount_type === 'percent' ? Number(form.value) : 0,
        amount_off: form.discount_type === 'fixed' ? Number(form.value) : 0,
        min_order: Number(form.min_order),
        usage_limit: form.usage_limit.trim() === '' ? null : Number(form.usage_limit),
        applicable_to: form.applicable_to,
        active: form.active,
        expires_at: fromLocalInput(form.valid_until),
      };
      const result = editor?.id
        ? await sb.from('promo_codes').update(payload).eq('id', editor.id).select('id')
        : await sb.from('promo_codes').insert(payload).select('id');
      if (result.error) throw new Error(result.error.message);
      if (!wrote(result.data)) throw new Error(NOT_WRITTEN);
      toast.success(editor?.id ? 'تم حفظ الكوبون' : `أُنشئ الكوبون ${payload.code}`);
      setEditor(null);
      reload();
    } catch (err) {
      toast.error(errorText(err));
    } finally {
      setSaving(false);
    }
  });

  const deactivate = async (coupon: Coupon) => {
    const sb = requireClient();
    const { data: written, error: updateError } = await sb
      .from('promo_codes')
      .update({ active: false })
      .eq('id', coupon.id)
      .select('id');
    if (updateError) {
      toast.error(`تعذّر الإيقاف: ${updateError.message}`);
      return;
    }
    if (!wrote(written)) {
      toast.error(`تعذّر الإيقاف: ${NOT_WRITTEN}`);
      return;
    }
    toast.success(`تم إيقاف ${coupon.code}`);
    reload();
  };

  return (
    <>
      <PageHeader
        title="كوبونات الخصم"
        subtitle="أكواد الخصم التي يستخدمها الراكب عند الدفع. التحقق الفعلي يتم عبر الدالة validate_promo في قاعدة البيانات."
        actions={
          <>
            <button type="button" className={btnCls} onClick={() => openEditor(null)}>
              + كوبون جديد
            </button>
            <button type="button" className={ghostCls} onClick={reload}>
              تحديث
            </button>
          </>
        }
      />

      {error ? <div className="mb-4"><ErrorState message={error} onRetry={reload} /></div> : null}

      <div className="mb-4 grid gap-3 sm:grid-cols-3">
        <div className="rounded-lg border border-line bg-surface p-4">
          <div className="text-xs text-muted">استخدامات مسجّلة</div>
          <div className="text-2xl font-bold text-ink">{coupons.reduce((sum, coupon) => sum + coupon.uses, 0)}</div>
        </div>
        <div className="rounded-lg border border-line bg-surface p-4">
          <div className="text-xs text-muted">إجمالي الخصم الممنوح</div>
          <div className="text-2xl font-bold text-ink">{money(coupons.reduce((sum, coupon) => sum + coupon.saved, 0))}</div>
        </div>
        <div className="rounded-lg border border-line bg-surface p-4">
          <div className="text-xs text-muted">كوبونات جاهزة</div>
          <div className="text-2xl font-bold text-ink">{groups.active.length}</div>
        </div>
      </div>

      <Panel title="الكوبونات" description={`${visible.length} كوبون في هذا التبويب`}>
        <Tabs
          active={tab}
          onChange={(next) => setTab(next as 'active' | 'used' | 'expired')}
          items={[
            { id: 'active', label: 'جاهزة', count: groups.active.length },
            { id: 'used', label: 'مستخدمة', count: groups.used.length },
            { id: 'expired', label: 'منتهية', count: groups.expired.length },
          ]}
        />

        {loading ? (
          <SkeletonTable rows={4} cols={6} />
        ) : visible.length === 0 ? (
          <EmptyState
            icon="🎟️"
            title="لا كوبونات في هذا التبويب"
            message="أنشئ كوبونًا ليظهر في تبويب «جاهزة» حتى أول استخدام."
            action={
              <button type="button" className={btnCls} onClick={() => openEditor(null)}>
                + كوبون جديد
              </button>
            }
          />
        ) : (
          <>
            <div className="hidden md:block">
              <table className={tableCls}>
                <thead>
                  <tr className="border-b border-line">
                    <th className={thCls}>الكود</th>
                    <th className={thCls}>النوع</th>
                    <th className={thCls}>القيمة</th>
                    <th className={thCls}>أقل طلب</th>
                    <th className={thCls}>استخدامات</th>
                    <th className={thCls}>حد الاستخدام</th>
                    <th className={thCls}>ينطبق على</th>
                    <th className={thCls}>الانتهاء</th>
                    <th className={thCls}>الحالة</th>
                    <th className={thCls}>إجراءات</th>
                  </tr>
                </thead>
                <tbody>
                  {visible.map((coupon) => (
                    <tr key={coupon.id} className="border-b border-line/60">
                      <td className={cx(tdCls, 'font-mono font-semibold')} dir="ltr">
                        {coupon.code}
                      </td>
                      <td className={tdCls}>{coupon.percent_off > 0 ? 'نسبة' : 'مبلغ ثابت'}</td>
                      <td className={cx(tdCls, 'whitespace-nowrap')}>
                        {coupon.percent_off > 0 ? `${coupon.percent_off}٪` : money(coupon.amount_off)}
                      </td>
                      <td className={cx(tdCls, 'whitespace-nowrap')}>{money(coupon.min_order)}</td>
                      <td className={tdCls}>
                        {coupon.uses} <span className="text-2xs text-muted">({money(coupon.saved)})</span>
                      </td>
                      <td className={tdCls}>{coupon.usage_limit ?? 'بلا حد'}</td>
                      <td className={tdCls}>
                        {applicableOptions.find((option) => option.value === coupon.applicable_to)?.label ?? 'الكل'}
                      </td>
                      <td className={cx(tdCls, 'whitespace-nowrap')}>{coupon.expires_at ? dateOnly(coupon.expires_at) : 'بلا حد'}</td>
                      <td className={tdCls}>
                        <Badge tone={!coupon.active ? 'danger' : isExpired(coupon) ? 'warn' : 'ok'}>
                          {!coupon.active ? 'موقوف' : isExpired(coupon) ? 'منتهي' : 'فعّال'}
                        </Badge>
                      </td>
                      <td className={tdCls}>
                        <div className="flex gap-1">
                          <button type="button" className={ghostCls} onClick={() => openEditor(coupon)}>
                            تعديل
                          </button>
                          {coupon.active ? (
                            <ConfirmButton
                              label="إيقاف"
                              title={`إيقاف ${coupon.code}`}
                              message="لن يقبله التطبيق بعد الآن. يمكن إعادة تفعيله بالتعديل."
                              confirmLabel="إيقاف"
                              onConfirm={() => deactivate(coupon)}
                            />
                          ) : null}
                        </div>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>

            <div className="flex flex-col gap-2 md:hidden">
              {visible.map((coupon) => (
                <article key={coupon.id} className="rounded-md border border-line bg-surface2/60 p-3">
                  <div className="flex items-center justify-between">
                    <span className="font-mono font-semibold text-ink" dir="ltr">
                      {coupon.code}
                    </span>
                    <Badge tone={!coupon.active ? 'danger' : isExpired(coupon) ? 'warn' : 'ok'}>
                      {!coupon.active ? 'موقوف' : isExpired(coupon) ? 'منتهي' : 'فعّال'}
                    </Badge>
                  </div>
                  <div className="mt-1 text-2xs text-muted">
                    {coupon.percent_off > 0 ? `${coupon.percent_off}٪` : money(coupon.amount_off)} · أقل طلب{' '}
                    {money(coupon.min_order)} · {coupon.uses} استخدام
                  </div>
                  <button type="button" className={cx(ghostCls, 'mt-2')} onClick={() => openEditor(coupon)}>
                    تعديل
                  </button>
                </article>
              ))}
            </div>
          </>
        )}
      </Panel>

      <Modal
        open={editor != null}
        title={editor?.id ? `تعديل الكوبون ${editing?.code ?? ''}` : 'كوبون جديد'}
        onClose={() => setEditor(null)}
        footer={
          <>
            <button type="button" className={ghostCls} onClick={() => setEditor(null)}>
              إلغاء
            </button>
            <button type="button" className={btnCls} onClick={() => void save()} disabled={saving}>
              {saving ? 'جارٍ الحفظ…' : 'حفظ'}
            </button>
          </>
        }
      >
        <div className="grid gap-3 sm:grid-cols-2">
          <Field label="الكود *" error={errors.code?.message} hint="يُحوَّل تلقائيًا إلى أحرف كبيرة">
            <div className="flex gap-1.5">
              <input className={cx(inputCls, 'font-mono uppercase')} dir="ltr" {...register('code')} />
              <button type="button" className={ghostCls} onClick={() => setValue('code', randomCode())}>
                توليد
              </button>
            </div>
          </Field>
          <Field label="نوع الخصم">
            <select className={inputCls} {...register('discount_type')}>
              <option value="percent">نسبة مئوية</option>
              <option value="fixed">مبلغ ثابت</option>
            </select>
          </Field>
          <Field
            label={values.discount_type === 'percent' ? 'نسبة الخصم (٪) *' : 'مبلغ الخصم (ج.م) *'}
            error={errors.value?.message}
          >
            <input className={inputCls} dir="ltr" inputMode="decimal" {...register('value')} />
          </Field>
          <Field label="أقل قيمة للطلب" error={errors.min_order?.message}>
            <input className={inputCls} dir="ltr" inputMode="numeric" {...register('min_order')} />
          </Field>
          <Field label="حد الاستخدام" hint="اتركه فارغًا لاستخدام غير محدود" error={errors.usage_limit?.message}>
            <input className={inputCls} dir="ltr" inputMode="numeric" {...register('usage_limit')} />
          </Field>
          <Field label="ينطبق على">
            <select className={inputCls} {...register('applicable_to')}>
              {applicableOptions.map((option) => (
                <option key={option.value} value={option.value}>
                  {option.label}
                </option>
              ))}
            </select>
          </Field>
          <Field label="ينتهي في" hint="اتركه فارغًا لبلا حد زمني">
            <input className={inputCls} dir="ltr" type="datetime-local" {...register('valid_until')} />
          </Field>
          <div className="flex items-end">
            <Toggle
              checked={values.active}
              onChange={(next) => setValue('active', next)}
              label="فعّال"
              hint="الإيقاف يمنع الاستخدام فورًا بلا حذف."
            />
          </div>
        </div>
        <NotWired>
          حد الاستخدام ونطاق الخدمة يُنفَّذان في قاعدة البيانات عبر validate_promo (ترحيل 0038): الكود يتوقف عن
          العمل بعد بلوغ الحد، ويُرفض في طلبات طازة إن كان نطاقه غير «الكل» أو «طازة». النطاق للمشاوير والشحن
          والمدارس يُحفظ للأرشفة لأن الخصم اليوم يُطبَّق على طلبات طازة فقط. لا يوجد عمود «يبدأ من» في الجدول.
        </NotWired>
      </Modal>
    </>
  );
}
