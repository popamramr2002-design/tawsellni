'use client';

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
import { ConfirmButton } from '@/components/confirm';
import { useToast } from '@/components/toast';
import { dateOnly, downloadCsv } from '@/lib/format';
import { requireClient } from '@/lib/settings';
import { useAsync, useDebounced } from '@/lib/use-async';

type Role = 'rider' | 'captain' | 'parent' | 'admin';

type UserRow = {
  id: string;
  name: string;
  phone: string;
  role: string;
  status: string;
  rating: number;
  created_at: string;
  trips: number;
  vehicle: string;
  docs_verified: boolean;
  female_verified: boolean;
  children: number;
  active_subs: number;
};

const PAGE_SIZE = 50;
const ROLE_VALUES = ['rider', 'captain', 'admin'] as const;

const rawUsersToRows = (rows: Record<string, unknown>[]): UserRow[] =>
  rows.map((row) => ({
    id: String(row.id),
    name: String(row.name ?? '—'),
    phone: String(row.phone ?? '—'),
    role: String(row.role ?? 'rider'),
    status: String(row.status ?? 'active'),
    rating: Number(row.rating ?? 0),
    created_at: String(row.created_at ?? ''),
    trips: 0,
    vehicle: '',
    docs_verified: false,
    female_verified: false,
    children: 0,
    active_subs: 0,
  }));

const loadTab = async (
  tab: Role,
  page: number,
  search: string,
): Promise<{ rows: UserRow[]; total: number }> => {
  const sb = requireClient();
  const from = (page - 1) * PAGE_SIZE;
  const to = from + PAGE_SIZE - 1;
  const term = search.trim();

  if (tab === 'parent') {
    const [students, subs] = await Promise.all([
      sb.from('students').select('id, guardian_id'),
      sb.from('school_subscriptions').select('id, guardian_id, status'),
    ]);
    if (students.error) throw new Error(students.error.message);
    if (subs.error) throw new Error(subs.error.message);

    const childCount = new Map<string, number>();
    for (const row of (students.data ?? []) as { guardian_id: string }[]) {
      childCount.set(row.guardian_id, (childCount.get(row.guardian_id) ?? 0) + 1);
    }
    const subsCount = new Map<string, number>();
    for (const row of (subs.data ?? []) as { guardian_id: string; status: string }[]) {
      if (row.status !== 'active') continue;
      subsCount.set(row.guardian_id, (subsCount.get(row.guardian_id) ?? 0) + 1);
    }
    const ids = [...childCount.keys()];
    if (ids.length === 0) return { rows: [], total: 0 };

    const { data, error } = await sb
      .from('users')
      .select('id, name, phone, role, status, rating, created_at')
      .in('id', ids);
    if (error) throw new Error(error.message);

    let rows = rawUsersToRows((data ?? []) as Record<string, unknown>[]).map((row) => ({
      ...row,
      role: 'parent',
      children: childCount.get(row.id) ?? 0,
      active_subs: subsCount.get(row.id) ?? 0,
    }));
    if (term) {
      rows = rows.filter((row) => row.name.includes(term) || row.phone.includes(term));
    }
    return { rows: rows.slice(from, to + 1), total: rows.length };
  }

  let query = sb
    .from('users')
    .select('id, name, phone, role, status, rating, created_at', { count: 'exact' })
    .eq('role', tab)
    .order('created_at', { ascending: false })
    .range(from, to);
  if (term) query = query.or(`name.ilike.%${term}%,phone.ilike.%${term}%`);

  const { data, error, count } = await query;
  if (error) throw new Error(error.message);
  let rows = rawUsersToRows((data ?? []) as Record<string, unknown>[]);

  if (tab === 'rider' && rows.length > 0) {
    const { data: requests } = await sb
      .from('requests')
      .select('rider_id')
      .in('rider_id', rows.map((row) => row.id));
    const counts = new Map<string, number>();
    for (const row of (requests ?? []) as { rider_id: string }[]) {
      counts.set(row.rider_id, (counts.get(row.rider_id) ?? 0) + 1);
    }
    rows = rows.map((row) => ({ ...row, trips: counts.get(row.id) ?? 0 }));
  }

  if (tab === 'captain' && rows.length > 0) {
    const ids = rows.map((row) => row.id);
    const [profiles, vehicles] = await Promise.all([
      sb.from('captain_profiles').select('user_id, docs_verified, is_female_verified').in('user_id', ids),
      sb.from('vehicles').select('captain_id, type, brand, model, plate').in('captain_id', ids),
    ]);
    const profileMap = new Map(
      ((profiles.data ?? []) as {
        user_id: string;
        docs_verified: boolean;
        is_female_verified: boolean;
      }[]).map((profile) => [profile.user_id, profile]),
    );
    const vehicleMap = new Map<string, string>();
    for (const vehicle of (vehicles.data ?? []) as {
      captain_id: string;
      type: string;
      brand: string | null;
      model: string | null;
      plate: string | null;
    }[]) {
      vehicleMap.set(vehicle.captain_id, `${vehicle.type} ${vehicle.plate ?? ''}`.trim());
    }
    rows = rows.map((row) => ({
      ...row,
      docs_verified: Boolean(profileMap.get(row.id)?.docs_verified),
      female_verified: Boolean(profileMap.get(row.id)?.is_female_verified),
      vehicle: vehicleMap.get(row.id) ?? '—',
    }));
  }

  return { rows, total: count ?? rows.length };
};

const TABS: { id: Role; label: string }[] = [
  { id: 'rider', label: 'الركاب' },
  { id: 'captain', label: 'الكباتن' },
  { id: 'parent', label: 'أولياء الأمور' },
  { id: 'admin', label: 'الإدارة' },
];

export default function UsersPage() {
  const toast = useToast();
  const [tab, setTab] = useState<Role>('rider');
  const [page, setPage] = useState(1);
  const [search, setSearch] = useState('');
  const debounced = useDebounced(search, 300);
  const [detail, setDetail] = useState<UserRow | null>(null);
  const [roleDraft, setRoleDraft] = useState<{ user: UserRow; role: string } | null>(null);

  const { data, loading, error, reload, setData } = useAsync(
    () => loadTab(tab, page, debounced),
    [tab, page, debounced],
  );

  const rows = data?.rows ?? [];
  const total = data?.total ?? 0;
  const pages = Math.max(1, Math.ceil(total / PAGE_SIZE));

  const setStatus = async (user: UserRow, blocked: boolean) => {
    const sb = requireClient();
    const { error: updateError } = await sb
      .from('users')
      .update({ status: blocked ? 'blocked' : 'active', updated_at: new Date().toISOString() })
      .eq('id', user.id);
    if (updateError) {
      toast.error(`تعذّر التحديث: ${updateError.message}`);
      return;
    }
    toast.success(blocked ? `تم حظر «${user.name}»` : `تم رفع الحظر عن «${user.name}»`);
    setData({ rows: rows.map((row) => (row.id === user.id ? { ...row, status: blocked ? 'blocked' : 'active' } : row)), total });
  };

  const verify = async (user: UserRow) => {
    const sb = requireClient();
    const { error: rpcError } = await sb.rpc('refresh_docs_verified', { p_captain: user.id });
    if (rpcError) {
      const { error: directError } = await sb
        .from('captain_profiles')
        .update({ docs_verified: true })
        .eq('user_id', user.id);
      if (directError) {
        toast.error(`تعذّر التحقق: ${directError.message}`);
        return;
      }
      toast.success('تم تعليم الوثائق كمتحققة');
    } else {
      toast.success('أُعيد احتساب التحقق من الوثائق المعتمدة');
    }
    reload();
  };

  const changeRole = async () => {
    if (!roleDraft) return;
    const sb = requireClient();
    const { error: updateError } = await sb.from('users').update({ role: roleDraft.role }).eq('id', roleDraft.user.id);
    if (updateError) {
      toast.error(`تعذّر تغيير الدور: ${updateError.message}`);
      return;
    }
    toast.success(`دور «${roleDraft.user.name}» أصبح ${roleDraft.role}`);
    setRoleDraft(null);
    reload();
  };

  const exportCsv = () => {
    if (rows.length === 0) {
      toast.error('لا صفوف لتصديرها.');
      return;
    }
    downloadCsv(`users-${tab}-page-${page}`, rows as unknown as Record<string, unknown>[]);
  };

  const columns = useMemo(() => {
    if (tab === 'captain') return ['الاسم', 'الهاتف', 'المركبة', 'التقييم', 'أنثى موثقة', 'الوثائق', 'الحالة'];
    if (tab === 'parent') return ['الاسم', 'الهاتف', 'عدد الأبناء', 'اشتراكات نشطة', 'الحالة'];
    if (tab === 'admin') return ['الاسم', 'الهاتف', 'تاريخ الانضمام', 'الحالة'];
    return ['الاسم', 'الهاتف', 'عدد الطلبات', 'التقييم', 'الحالة'];
  }, [tab]);

  return (
    <>
      <PageHeader
        title="المستخدمون"
        subtitle="الركاب والكباتن وأولياء الأمور والإدارة. الحظر يوقف الحساب، والتحقق يعتمد على الوثائق المعتمدة."
        actions={
          <>
            <button type="button" className={ghostCls} onClick={exportCsv}>
              تصدير CSV
            </button>
            <button type="button" className={ghostCls} onClick={reload}>
              تحديث
            </button>
          </>
        }
      />

      {error ? <div className="mb-4"><ErrorState message={error} onRetry={reload} /></div> : null}

      <Panel
        title="المستخدمون"
        description={`${total} حساب في هذا التبويب`}
        actions={
          <Field label="بحث" className="w-56">
            <input
              className={inputCls}
              placeholder="بالاسم أو رقم الهاتف"
              value={search}
              onChange={(event) => {
                setSearch(event.target.value);
                setPage(1);
              }}
            />
          </Field>
        }
      >
        <Tabs
          active={tab}
          onChange={(next) => {
            setTab(next as Role);
            setPage(1);
          }}
          items={TABS.map((item) => ({ id: item.id, label: item.label }))}
        />

        {loading ? (
          <SkeletonTable rows={6} cols={6} />
        ) : rows.length === 0 ? (
          <EmptyState
            icon="👥"
            title="لا حسابات"
            message={
              tab === 'parent'
                ? 'لا يوجد أولياء أمور مسجّلون بعد (يُشتق هذا التبويب من أبناء مسجّلين في students).'
                : 'لا نتائج مطابقة.'
            }
          />
        ) : (
          <>
            <div className="hidden md:block">
              <table className={tableCls}>
                <thead>
                  <tr className="border-b border-line">
                    {columns.map((column) => (
                      <th key={column} className={thCls}>
                        {column}
                      </th>
                    ))}
                    <th className={thCls}>إجراءات</th>
                  </tr>
                </thead>
                <tbody>
                  {rows.map((user) => (
                    <tr key={user.id} className="border-b border-line/60">
                      <td className={tdCls}>
                        <button type="button" className="font-semibold text-ink hover:text-brand" onClick={() => setDetail(user)}>
                          {user.name}
                        </button>
                      </td>
                      <td className={cx(tdCls, 'whitespace-nowrap')} dir="ltr">
                        {user.phone}
                      </td>
                      {tab === 'captain' ? (
                        <>
                          <td className={tdCls}>{user.vehicle}</td>
                          <td className={tdCls}>{Number(user.rating).toFixed(1)}</td>
                          <td className={tdCls}>
                            <Badge tone={user.female_verified ? 'ok' : 'warn'}>{user.female_verified ? 'موثقة' : '—'}</Badge>
                          </td>
                          <td className={tdCls}>
                            <Badge tone={user.docs_verified ? 'ok' : 'warn'}>
                              {user.docs_verified ? 'متحققة' : 'ناقصة'}
                            </Badge>
                          </td>
                        </>
                      ) : tab === 'parent' ? (
                        <>
                          <td className={tdCls}>{user.children}</td>
                          <td className={tdCls}>{user.active_subs}</td>
                        </>
                      ) : tab === 'admin' ? (
                        <td className={tdCls}>{dateOnly(user.created_at)}</td>
                      ) : (
                        <>
                          <td className={tdCls}>{user.trips}</td>
                          <td className={tdCls}>{Number(user.rating).toFixed(1)}</td>
                        </>
                      )}
                      <td className={tdCls}>
                        <Badge tone={user.status === 'active' ? 'ok' : 'danger'}>
                          {user.status === 'active' ? 'نشط' : 'محظور'}
                        </Badge>
                      </td>
                      <td className={tdCls}>
                        <div className="flex flex-wrap gap-1">
                          <button type="button" className={ghostCls} onClick={() => setDetail(user)}>
                            تفاصيل
                          </button>
                          {tab === 'captain' ? (
                            <button type="button" className={ghostCls} onClick={() => void verify(user)}>
                              تحقق
                            </button>
                          ) : null}
                          {tab !== 'parent' ? (
                            <button type="button" className={ghostCls} onClick={() => setRoleDraft({ user, role: user.role })}>
                              الدور
                            </button>
                          ) : null}
                          {user.status === 'active' ? (
                            <ConfirmButton
                              label="حظر"
                              title={`حظر «${user.name}»`}
                              message="لن يستطيع الحساب استخدام التطبيق حتى رفع الحظر."
                              confirmLabel="حظر"
                              onConfirm={() => setStatus(user, true)}
                            />
                          ) : (
                            <button type="button" className={btnCls} onClick={() => void setStatus(user, false)}>
                              رفع الحظر
                            </button>
                          )}
                        </div>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>

            <div className="flex flex-col gap-2 md:hidden">
              {rows.map((user) => (
                <article key={user.id} className="rounded-xl border border-line bg-surface2/60 p-3">
                  <div className="flex items-start justify-between gap-2">
                    <div>
                      <div className="font-semibold text-ink">{user.name}</div>
                      <div className="text-[11px] text-muted" dir="ltr">
                        {user.phone}
                      </div>
                    </div>
                    <Badge tone={user.status === 'active' ? 'ok' : 'danger'}>
                      {user.status === 'active' ? 'نشط' : 'محظور'}
                    </Badge>
                  </div>
                  <button type="button" className={cx(ghostCls, 'mt-2')} onClick={() => setDetail(user)}>
                    تفاصيل
                  </button>
                </article>
              ))}
            </div>

            <div className="mt-3 flex flex-wrap items-center justify-between gap-2 text-xs text-muted">
              <span>
                صفحة {page} من {pages} — {total} حساب
              </span>
              <div className="flex gap-1.5">
                <button
                  type="button"
                  className={ghostCls}
                  disabled={page <= 1}
                  onClick={() => setPage((current) => Math.max(1, current - 1))}
                >
                  السابق
                </button>
                <button
                  type="button"
                  className={ghostCls}
                  disabled={page >= pages}
                  onClick={() => setPage((current) => Math.min(pages, current + 1))}
                >
                  التالي
                </button>
              </div>
            </div>
          </>
        )}
      </Panel>

      <Modal open={detail != null} title="تفاصيل الحساب" onClose={() => setDetail(null)} width="max-w-lg">
        {detail ? (
          <dl className="grid grid-cols-2 gap-2 text-[13px]">
            <div>
              <dt className="text-[11px] text-muted">الاسم</dt>
              <dd className="m-0 text-ink">{detail.name}</dd>
            </div>
            <div>
              <dt className="text-[11px] text-muted">الهاتف</dt>
              <dd className="m-0 text-ink" dir="ltr">
                {detail.phone}
              </dd>
            </div>
            <div>
              <dt className="text-[11px] text-muted">الدور</dt>
              <dd className="m-0 text-ink">{detail.role}</dd>
            </div>
            <div>
              <dt className="text-[11px] text-muted">الحالة</dt>
              <dd className="m-0 text-ink">{detail.status}</dd>
            </div>
            <div>
              <dt className="text-[11px] text-muted">التقييم</dt>
              <dd className="m-0 text-ink">{Number(detail.rating).toFixed(1)}</dd>
            </div>
            <div>
              <dt className="text-[11px] text-muted">تاريخ الانضمام</dt>
              <dd className="m-0 text-ink">{dateOnly(detail.created_at)}</dd>
            </div>
            {detail.role === 'captain' ? (
              <>
                <div>
                  <dt className="text-[11px] text-muted">المركبة</dt>
                  <dd className="m-0 text-ink">{detail.vehicle || '—'}</dd>
                </div>
                <div>
                  <dt className="text-[11px] text-muted">الوثائق</dt>
                  <dd className="m-0 text-ink">{detail.docs_verified ? 'متحققة' : 'ناقصة'}</dd>
                </div>
              </>
            ) : null}
            {detail.role === 'parent' ? (
              <>
                <div>
                  <dt className="text-[11px] text-muted">عدد الأبناء</dt>
                  <dd className="m-0 text-ink">{detail.children}</dd>
                </div>
                <div>
                  <dt className="text-[11px] text-muted">اشتراكات نشطة</dt>
                  <dd className="m-0 text-ink">{detail.active_subs}</dd>
                </div>
              </>
            ) : null}
            <div className="col-span-2">
              <dt className="text-[11px] text-muted">المعرّف</dt>
              <dd className="m-0 font-mono text-[11px] text-muted" dir="ltr">
                {detail.id}
              </dd>
            </div>
          </dl>
        ) : null}
      </Modal>

      <Modal
        open={roleDraft != null}
        title="تغيير الدور"
        onClose={() => setRoleDraft(null)}
        width="max-w-md"
        footer={
          <>
            <button type="button" className={ghostCls} onClick={() => setRoleDraft(null)}>
              إلغاء
            </button>
            <button type="button" className={btnCls} onClick={() => void changeRole()}>
              تأكيد التغيير
            </button>
          </>
        }
      >
        {roleDraft ? (
          <>
            <p className="m-0 mb-2 text-sm text-muted">
              الحساب: <strong className="text-ink">{roleDraft.user.name}</strong>
            </p>
            <Field label="الدور الجديد" hint="الأدوار المتاحة في قاعدة البيانات: rider / captain / admin">
              <select
                className={inputCls}
                value={roleDraft.role}
                onChange={(event) => setRoleDraft({ ...roleDraft, role: event.target.value })}
              >
                {ROLE_VALUES.map((role) => (
                  <option key={role} value={role}>
                    {role}
                  </option>
                ))}
              </select>
            </Field>
          </>
        ) : null}
      </Modal>
    </>
  );
}
