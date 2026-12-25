'use client';

import Link from 'next/link';
import { useMemo, useState } from 'react';
import {
  Badge,
  EmptyState,
  ErrorState,
  Field,
  Modal,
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
import { dateOnly, money } from '@/lib/format';
import { statusOf } from '@/lib/status';
import { requireClient } from '@/lib/settings';
import { NOT_WRITTEN, wrote } from '@/lib/write';
import { useAsync } from '@/lib/use-async';

type School = {
  id: string;
  name: string;
  area: string;
  address: string;
  phone: string | null;
  logo_url: string | null;
  active: boolean;
  monthly_price: number;
  quarterly_price: number;
  annual_price: number;
};

type Route = { id: string; school_id: string; name: string; direction: string; seats: number; active: boolean };
type Student = { id: string; school_id: string; name: string; grade: string; active: boolean };
type Invoice = { id: string; school_id: string; period: string; total: number; status: string; due_date: string };

const loadSchools = async () => {
  const sb = requireClient();
  const [schools, routes, students, invoices] = await Promise.all([
    sb
      .from('schools')
      .select(
        'id, name, area, address, phone, logo_url, active, monthly_price, quarterly_price, annual_price',
      )
      .order('name', { ascending: true }),
    sb.from('school_routes').select('id, school_id, name, direction, seats, active'),
    sb.from('students').select('id, school_id, name, grade, active'),
    sb.from('school_invoices').select('id, school_id, period, total, status, due_date'),
  ]);
  if (schools.error) throw new Error(`تعذّر تحميل المدارس: ${schools.error.message}`);
  return {
    schools: (schools.data ?? []) as School[],
    routes: (routes.data ?? []) as Route[],
    students: (students.data ?? []) as Student[],
    invoices: (invoices.data ?? []) as Invoice[],
  };
};

export default function SchoolsPage() {
  const toast = useToast();
  const [search, setSearch] = useState('');
  const [status, setStatus] = useState('all');
  const [detail, setDetail] = useState<{ school: School; tab: 'routes' | 'students' | 'invoices' } | null>(null);
  const { data, loading, error, reload } = useAsync(loadSchools, []);

  const schools = useMemo(() => data?.schools ?? [], [data]);
  const routes = useMemo(() => data?.routes ?? [], [data]);
  const students = useMemo(() => data?.students ?? [], [data]);
  const invoices = useMemo(() => data?.invoices ?? [], [data]);

  const visible = useMemo(() => {
    const q = search.trim();
    return schools.filter((school) => {
      if (status === 'active' && !school.active) return false;
      if (status === 'inactive' && school.active) return false;
      if (!q) return true;
      return school.name.includes(q) || school.area.includes(q) || (school.phone ?? '').includes(q);
    });
  }, [schools, search, status]);

  const countFor = (schoolId: string, list: { school_id: string }[]) =>
    list.filter((row) => row.school_id === schoolId).length;

  const pendingFor = (schoolId: string) =>
    invoices.filter((invoice) => invoice.school_id === schoolId && invoice.status !== 'paid');

  const toggleActive = async (school: School) => {
    const sb = requireClient();
    const { data: written, error: updateError } = await sb
      .from('schools')
      .update({ active: !school.active })
      .eq('id', school.id)
      .select('id');
    if (updateError) {
      toast.error(`تعذّر تحديث حالة المدرسة: ${updateError.message}`);
      return;
    }
    if (!wrote(written)) {
      toast.error(`تعذّر تحديث حالة المدرسة: ${NOT_WRITTEN}`);
      return;
    }
    toast.success(`«${school.name}» ${school.active ? 'أُخفيت من التطبيق' : 'أصبحت ظاهرة'}`);
    reload();
  };

  const detailRows = (() => {
    if (!detail) return null;
    if (detail.tab === 'routes') {
      const rows = routes.filter((route) => route.school_id === detail.school.id);
      return rows.length === 0 ? (
        <EmptyState icon="🛣" title="لا خطوط لهذه المدرسة" message="تُنشأ الخطوط من تطبيق الكابتن أو من صفحة الاشتراكات." />
      ) : (
        <table className={tableCls}>
          <thead>
            <tr className="border-b border-line">
              <th className={thCls}>الخط</th>
              <th className={thCls}>الاتجاه</th>
              <th className={thCls}>مقاعد</th>
              <th className={thCls}>الحالة</th>
            </tr>
          </thead>
          <tbody>
            {rows.map((route) => (
              <tr key={route.id} className="border-b border-line/50">
                <td className={tdCls}>{route.name}</td>
                <td className={tdCls}>{route.direction === 'morning' ? 'صباحي' : 'عودة'}</td>
                <td className={tdCls}>{route.seats}</td>
                <td className={tdCls}>
                  <Badge tone={route.active ? 'ok' : 'warn'}>{route.active ? 'نشط' : 'موقوف'}</Badge>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      );
    }
    if (detail.tab === 'students') {
      const rows = students.filter((student) => student.school_id === detail.school.id);
      return rows.length === 0 ? (
        <EmptyState icon="🎒" title="لا طلاب مسجّلون" message="يُسجّل ولي الأمر أبناءه من تطبيقه." />
      ) : (
        <table className={tableCls}>
          <thead>
            <tr className="border-b border-line">
              <th className={thCls}>الطالب</th>
              <th className={thCls}>الصف</th>
              <th className={thCls}>الحالة</th>
            </tr>
          </thead>
          <tbody>
            {rows.map((student) => (
              <tr key={student.id} className="border-b border-line/50">
                <td className={tdCls}>{student.name}</td>
                <td className={tdCls}>{student.grade}</td>
                <td className={tdCls}>
                  <Badge tone={student.active ? 'ok' : 'warn'}>{student.active ? 'نشط' : 'موقوف'}</Badge>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      );
    }
    const rows = pendingFor(detail.school.id);
    return rows.length === 0 ? (
      <EmptyState icon="🧾" title="لا فواتير معلّقة" message="كل فواتير هذه المدرسة محصّلة." />
    ) : (
      <table className={tableCls}>
        <thead>
          <tr className="border-b border-line">
            <th className={thCls}>الفترة</th>
            <th className={thCls}>القيمة</th>
            <th className={thCls}>الاستحقاق</th>
            <th className={thCls}>الحالة</th>
          </tr>
        </thead>
        <tbody>
          {rows.map((invoice) => (
            <tr key={invoice.id} className="border-b border-line/50">
              <td className={tdCls}>{invoice.period}</td>
              <td className={tdCls}>{money(invoice.total)}</td>
              <td className={tdCls}>{dateOnly(invoice.due_date)}</td>
              <td className={tdCls}>
                <Badge tone={statusOf(invoice.status).tone}>{statusOf(invoice.status).label}</Badge>
              </td>
            </tr>
          ))}
        </tbody>
      </table>
    );
  })();

  return (
    <>
      <PageHeader
        title="المدارس"
        subtitle="ملف كل مدرسة وأسعارها ووسائل الاتصال بها، مع خطوطها وطلابها وفواتيرها المعلّقة."
        actions={
          <>
            <Link href="/schools/edit" className={btnCls}>
              + إضافة مدرسة
            </Link>
            <button type="button" className={ghostCls} onClick={reload}>
              تحديث
            </button>
          </>
        }
      />

      {error ? <div className="mb-4"><ErrorState message={error} onRetry={reload} /></div> : null}

      <Panel
        title="قائمة المدارس"
        description={`${visible.length} من ${schools.length} مدرسة`}
        actions={
          <Field label="بحث" className="w-52">
            <input
              className={inputCls}
              placeholder="بالاسم أو المنطقة أو الهاتف"
              value={search}
              onChange={(event) => setSearch(event.target.value)}
            />
          </Field>
        }
      >
        <Tabs
          active={status}
          onChange={setStatus}
          items={[
            { id: 'all', label: 'الكل', count: schools.length },
            { id: 'active', label: 'ظاهرة', count: schools.filter((school) => school.active).length },
            { id: 'inactive', label: 'مخفية', count: schools.filter((school) => !school.active).length },
          ]}
        />

        {loading ? (
          <SkeletonTable rows={5} cols={6} />
        ) : visible.length === 0 ? (
          <EmptyState
            icon="🏫"
            title={schools.length === 0 ? 'لا مدارس بعد' : 'لا نتائج'}
            message={schools.length === 0 ? 'أضف أول مدرسة لتبدأ استقبال اشتراكات النقل.' : 'جرّب بحثًا آخر.'}
            action={
              <Link href="/schools/edit" className={btnCls}>
                + إضافة مدرسة
              </Link>
            }
          />
        ) : (
          <>
            <div className="hidden md:block">
              <table className={tableCls}>
                <thead>
                  <tr className="border-b border-line">
                    <th className={thCls}>المدرسة</th>
                    <th className={thCls}>المنطقة</th>
                    <th className={thCls}>الهاتف</th>
                    <th className={thCls}>طلاب</th>
                    <th className={thCls}>خطوط</th>
                    <th className={thCls}>فواتير معلّقة</th>
                    <th className={thCls}>شهري</th>
                    <th className={thCls}>الحالة</th>
                    <th className={thCls}>إجراءات</th>
                  </tr>
                </thead>
                <tbody>
                  {visible.map((school) => {
                    const pending = pendingFor(school.id);
                    return (
                      <tr key={school.id} className="border-b border-line/60">
                        <td className={tdCls}>
                          <div className="flex items-center gap-2">
                            <span className="grid h-9 w-9 place-items-center overflow-hidden rounded-sm border border-line bg-[var(--surface-2)]">
                              {school.logo_url ? (
                                // eslint-disable-next-line @next/next/no-img-element
                                <img src={school.logo_url} alt={school.name} className="h-full w-full object-cover" />
                              ) : (
                                '🏫'
                              )}
                            </span>
                            <div>
                              <div className="font-semibold">{school.name}</div>
                              <div className="max-w-[200px] truncate text-2xs text-muted">{school.address}</div>
                            </div>
                          </div>
                        </td>
                        <td className={tdCls}>{school.area}</td>
                        <td className={cx(tdCls, 'whitespace-nowrap')} dir="ltr">
                          {school.phone ?? '—'}
                        </td>
                        <td className={tdCls}>{countFor(school.id, students)}</td>
                        <td className={tdCls}>{countFor(school.id, routes)}</td>
                        <td className={tdCls}>
                          {pending.length > 0 ? <Badge tone="warn">{pending.length}</Badge> : <span className="text-muted">0</span>}
                        </td>
                        <td className={cx(tdCls, 'whitespace-nowrap')}>{money(school.monthly_price)}</td>
                        <td className={tdCls}>
                          <button
                            type="button"
                            role="switch"
                            aria-checked={school.active}
                            aria-label={`تبديل حالة ${school.name}`}
                            onClick={() => void toggleActive(school)}
                            className={cx(
                              'h-5 w-9 rounded-full border transition',
                              school.active ? 'border-ok bg-ok/70' : 'border-line bg-[var(--surface-2)]',
                            )}
                          >
                            <span
                              className={cx(
                                'block h-3.5 w-3.5 rounded-full bg-white',
                                school.active ? 'mr-0.5' : 'mr-[18px]',
                              )}
                            />
                          </button>
                        </td>
                        <td className={tdCls}>
                          <div className="flex flex-wrap gap-1">
                            <Link href={`/schools/edit?id=${school.id}`} className={ghostCls}>
                              تعديل
                            </Link>
                            <button
                              type="button"
                              className={ghostCls}
                              onClick={() => setDetail({ school, tab: 'routes' })}
                            >
                              خطوط
                            </button>
                            <button
                              type="button"
                              className={ghostCls}
                              onClick={() => setDetail({ school, tab: 'students' })}
                            >
                              طلاب
                            </button>
                            <button
                              type="button"
                              className={ghostCls}
                              onClick={() => setDetail({ school, tab: 'invoices' })}
                            >
                              فواتير
                            </button>
                          </div>
                        </td>
                      </tr>
                    );
                  })}
                </tbody>
              </table>
            </div>

            <div className="flex flex-col gap-2 md:hidden">
              {visible.map((school) => (
                <article key={school.id} className="rounded-md border border-line bg-surface2/60 p-3">
                  <div className="flex items-start justify-between gap-2">
                    <div>
                      <div className="font-semibold text-ink">{school.name}</div>
                      <div className="text-2xs text-muted">
                        {school.area} · {school.phone ?? 'بلا هاتف'}
                      </div>
                    </div>
                    <Badge tone={school.active ? 'ok' : 'warn'}>{school.active ? 'ظاهرة' : 'مخفية'}</Badge>
                  </div>
                  <div className="mt-2 grid grid-cols-3 gap-1 text-2xs text-muted">
                    <span>{countFor(school.id, students)} طالب</span>
                    <span>{countFor(school.id, routes)} خط</span>
                    <span>{pendingFor(school.id).length} فاتورة</span>
                  </div>
                  <div className="mt-2 flex gap-1.5">
                    <Link href={`/schools/edit?id=${school.id}`} className={ghostCls}>
                      تعديل
                    </Link>
                    <button type="button" className={ghostCls} onClick={() => setDetail({ school, tab: 'invoices' })}>
                      الفواتير
                    </button>
                  </div>
                </article>
              ))}
            </div>
          </>
        )}
      </Panel>

      <Modal
        open={detail != null}
        title={detail ? `${detail.school.name}` : ''}
        onClose={() => setDetail(null)}
        width="max-w-2xl"
      >
        {detail ? (
          <>
            <Tabs
              active={detail.tab}
              onChange={(tab) => setDetail({ school: detail.school, tab: tab as 'routes' | 'students' | 'invoices' })}
              items={[
                { id: 'routes', label: 'الخطوط', count: countFor(detail.school.id, routes) },
                { id: 'students', label: 'الطلاب', count: countFor(detail.school.id, students) },
                { id: 'invoices', label: 'الفواتير المعلّقة', count: pendingFor(detail.school.id).length },
              ]}
            />
            {detailRows}
          </>
        ) : null}
      </Modal>
    </>
  );
}
