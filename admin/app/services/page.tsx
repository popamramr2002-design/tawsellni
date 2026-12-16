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
import { useToast } from '@/components/toast';
import { ConfirmButton } from '@/components/confirm';
import { CATEGORY_OPTIONS, PRICING_OPTIONS, PROVIDER_OPTIONS, labelOf } from '@/lib/constants';
import { requireClient } from '@/lib/settings';
import { useAsync } from '@/lib/use-async';

export type ServiceRow = {
  id: string;
  code: string;
  name_ar: string;
  name_en: string;
  icon: string;
  image_url: string | null;
  description: string | null;
  category: string;
  provider_type: string;
  requester_type: string;
  pricing_model: string;
  requires_tracking: boolean;
  requires_approval: boolean;
  color_theme: string;
  sort_order: number;
  active: boolean;
};

const loadServices = async (): Promise<ServiceRow[]> => {
  const sb = requireClient();
  const { data, error } = await sb
    .from('services')
    .select(
      'id, code, name_ar, name_en, icon, image_url, description, category, provider_type, requester_type, pricing_model, requires_tracking, requires_approval, color_theme, sort_order, active',
    )
    .order('sort_order', { ascending: true });
  if (error) throw new Error(`تعذّر تحميل الخدمات: ${error.message}`);
  return (data ?? []) as ServiceRow[];
};

export default function ServicesPage() {
  const toast = useToast();
  const [search, setSearch] = useState('');
  const [category, setCategory] = useState('all');
  const [status, setStatus] = useState('all');
  const [busyId, setBusyId] = useState<string | null>(null);

  const { data, loading, error, reload, setData } = useAsync<ServiceRow[]>(loadServices, []);

  const rows = useMemo(() => data ?? [], [data]);

  const visible = useMemo(() => {
    const q = search.trim().toLowerCase();
    return rows.filter((row) => {
      if (category !== 'all' && row.category !== category) return false;
      if (status === 'active' && !row.active) return false;
      if (status === 'hidden' && row.active) return false;
      if (!q) return true;
      return (
        row.name_ar.toLowerCase().includes(q) ||
        row.name_en.toLowerCase().includes(q) ||
        row.code.toLowerCase().includes(q)
      );
    });
  }, [rows, search, category, status]);

  const toggleActive = async (row: ServiceRow) => {
    const sb = requireClient();
    setBusyId(row.id);
    const next = !row.active;
    const { error: updateError } = await sb
      .from('services')
      .update({ active: next, updated_at: new Date().toISOString() })
      .eq('id', row.id);
    setBusyId(null);
    if (updateError) {
      toast.error(`تعذّر تحديث «${row.name_ar}»: ${updateError.message}`);
      return;
    }
    setData(rows.map((item) => (item.id === row.id ? { ...item, active: next } : item)));
    toast.success(next ? `تم تفعيل «${row.name_ar}»` : `تم إخفاء «${row.name_ar}» من التطبيق`);
  };

  const remove = async (row: ServiceRow) => {
    const sb = requireClient();
    const { error: deleteError } = await sb.from('services').delete().eq('id', row.id);
    if (deleteError) {
      toast.error(`تعذّر حذف «${row.name_ar}»: ${deleteError.message}`);
      return;
    }
    setData(rows.filter((item) => item.id !== row.id));
    toast.success(`تم حذف «${row.name_ar}»`);
  };

  return (
    <>
      <PageHeader
        title="الخدمات"
        subtitle="الخدمات التي تظهر في تطبيق الراكب: النقل، الشحن، طازة، المدارس وغيرها. الإخفاء يزيلها من التطبيق دون حذف بياناتها."
        actions={
          <>
            <Link href="/services/edit" className={btnCls}>
              + إضافة خدمة
            </Link>
            <button type="button" className={ghostCls} onClick={reload}>
              تحديث
            </button>
          </>
        }
      />

      {error ? <div className="mb-4"><ErrorState message={error} onRetry={reload} /></div> : null}

      <Panel
        title="قائمة الخدمات"
        description={`${visible.length} من ${rows.length} خدمة`}
        actions={
          <div className="flex flex-wrap items-end gap-2">
            <Field label="بحث" className="w-52">
              <input
                className={inputCls}
                placeholder="بالاسم العربي أو الإنجليزي"
                value={search}
                onChange={(event) => setSearch(event.target.value)}
              />
            </Field>
            <Field label="التصنيف" className="w-36">
              <select className={inputCls} value={category} onChange={(event) => setCategory(event.target.value)}>
                <option value="all">كل التصنيفات</option>
                {CATEGORY_OPTIONS.map((option) => (
                  <option key={option.value} value={option.value}>
                    {option.label}
                  </option>
                ))}
              </select>
            </Field>
          </div>
        }
      >
        <Tabs
          active={category}
          onChange={setCategory}
          items={[
            { id: 'all', label: 'كل التصنيفات' },
            ...CATEGORY_OPTIONS.map((option) => ({ id: option.value, label: option.label })),
          ]}
        />
        <Tabs
          active={status}
          onChange={setStatus}
          items={[
            { id: 'all', label: 'الكل', count: rows.length },
            { id: 'active', label: 'ظاهرة', count: rows.filter((row) => row.active).length },
            { id: 'hidden', label: 'مخفية', count: rows.filter((row) => !row.active).length },
          ]}
        />

        {loading ? (
          <SkeletonTable rows={5} cols={6} />
        ) : visible.length === 0 ? (
          <EmptyState
            title={rows.length === 0 ? 'لا توجد خدمات بعد' : 'لا نتائج مطابقة'}
            message={
              rows.length === 0
                ? 'ابدأ بإضافة أول خدمة لتظهر في التطبيق.'
                : 'جرّب تعديل البحث أو التصنيف.'
            }
            action={
              rows.length === 0 ? (
                <Link href="/services/edit" className={btnCls}>
                  + إضافة خدمة
                </Link>
              ) : (
                <button
                  type="button"
                  className={ghostCls}
                  onClick={() => {
                    setSearch('');
                    setCategory('all');
                    setStatus('all');
                  }}
                >
                  مسح المرشّحات
                </button>
              )
            }
          />
        ) : (
          <>
            <div className="hidden md:block">
              <table className={tableCls}>
                <thead>
                  <tr className="border-b border-line">
                    <th className={thCls}>الخدمة</th>
                    <th className={thCls}>الكود</th>
                    <th className={thCls}>التصنيف</th>
                    <th className={thCls}>التسعير</th>
                    <th className={thCls}>مقدّم الخدمة</th>
                    <th className={thCls}>الترتيب</th>
                    <th className={thCls}>الحالة</th>
                    <th className={thCls}>إجراءات</th>
                  </tr>
                </thead>
                <tbody>
                  {visible.map((row) => (
                    <tr key={row.id} className="border-b border-line/60">
                      <td className={tdCls}>
                        <div className="flex items-center gap-2">
                          <span
                            className="grid h-8 w-8 place-items-center rounded-lg text-sm"
                            style={{ backgroundColor: `${row.color_theme}22`, color: row.color_theme }}
                            aria-hidden
                          >
                            {row.icon.length <= 2 ? row.icon : '🧩'}
                          </span>
                          <div>
                            <div className="font-semibold">{row.name_ar}</div>
                            <div className="text-[11px] text-muted">{row.name_en}</div>
                          </div>
                        </div>
                      </td>
                      <td className={cx(tdCls, 'font-mono text-[11px] text-muted')}>{row.code}</td>
                      <td className={tdCls}>{labelOf(CATEGORY_OPTIONS, row.category)}</td>
                      <td className={tdCls}>{labelOf(PRICING_OPTIONS, row.pricing_model)}</td>
                      <td className={tdCls}>{labelOf(PROVIDER_OPTIONS, row.provider_type)}</td>
                      <td className={tdCls}>{row.sort_order}</td>
                      <td className={tdCls}>
                        <button
                          type="button"
                          role="switch"
                          aria-checked={row.active}
                          aria-label={`${row.active ? 'إخفاء' : 'إظهار'} ${row.name_ar}`}
                          disabled={busyId === row.id}
                          onClick={() => void toggleActive(row)}
                          className={cx(
                            'h-5 w-9 rounded-full border transition',
                            row.active ? 'border-ok bg-ok/70' : 'border-line bg-[#0d1626]',
                          )}
                        >
                          <span
                            className={cx('block h-3.5 w-3.5 rounded-full bg-white', row.active ? 'mr-0.5' : 'mr-[18px]')}
                          />
                        </button>
                      </td>
                      <td className={tdCls}>
                        <div className="flex items-center gap-1.5">
                          <Link href={`/services/edit?id=${row.id}`} className={ghostCls}>
                            تعديل
                          </Link>
                          <ConfirmButton
                            label="حذف"
                            title={`حذف «${row.name_ar}»`}
                            message="سيُحذف صف الخدمة نهائيًا. إن كانت مستخدمة سابقًا فالأفضل إخفاؤها بدل الحذف."
                            onConfirm={() => remove(row)}
                          />
                        </div>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>

            <div className="flex flex-col gap-2 md:hidden">
              {visible.map((row) => (
                <article key={row.id} className="rounded-xl border border-line bg-surface2/60 p-3">
                  <div className="flex items-start justify-between gap-2">
                    <div>
                      <div className="font-semibold text-ink">{row.name_ar}</div>
                      <div className="text-[11px] text-muted">{row.name_en}</div>
                    </div>
                    <Badge tone={row.active ? 'ok' : 'warn'}>{row.active ? 'ظاهرة' : 'مخفية'}</Badge>
                  </div>
                  <dl className="mt-2 grid grid-cols-2 gap-1 text-[11.5px] text-muted">
                    <div>التصنيف: {labelOf(CATEGORY_OPTIONS, row.category)}</div>
                    <div>التسعير: {labelOf(PRICING_OPTIONS, row.pricing_model)}</div>
                    <div>المقدّم: {labelOf(PROVIDER_OPTIONS, row.provider_type)}</div>
                    <div>الترتيب: {row.sort_order}</div>
                  </dl>
                  <div className="mt-3 flex flex-wrap gap-1.5">
                    <Link href={`/services/edit?id=${row.id}`} className={ghostCls}>
                      تعديل
                    </Link>
                    <button type="button" className={ghostCls} onClick={() => void toggleActive(row)}>
                      {row.active ? 'إخفاء' : 'إظهار'}
                    </button>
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
