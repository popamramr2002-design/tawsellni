'use client';

import { useCallback, useEffect, useState } from 'react';
import { getSupabase } from '@/lib/supabase';
import { NOT_WRITTEN, wrote } from '@/lib/write';
import { Badge, Empty, Loading, Notice, PageHead, date } from '@/components/ui';

type Complaint = {
  id: string;
  trip_id: string | null;
  from_user: string;
  subject: string;
  body: string;
  status: 'open' | 'under_review' | 'resolved' | 'rejected';
  admin_reply: string | null;
  created_at: string;
};

type UserRow = { id: string; name: string | null; phone: string | null; role: string };

const STATUS_LABEL: Record<Complaint['status'], string> = {
  open: 'مفتوحة',
  under_review: 'قيد المراجعة',
  resolved: 'تم الحل',
  rejected: 'مرفوضة',
};

export default function ComplaintsPage() {
  const [rows, setRows] = useState<Complaint[]>([]);
  const [users, setUsers] = useState<Record<string, UserRow>>({});
  const [filter, setFilter] = useState<'open' | 'all'>('open');
  const [loading, setLoading] = useState(true);
  const [message, setMessage] = useState<{ tone: 'ok' | 'error'; text: string } | null>(null);

  const load = useCallback(async () => {
    const sb = getSupabase();
    if (!sb) return;
    setLoading(true);
    let query = sb.from('complaints').select('id, trip_id, from_user, subject, body, status, admin_reply, created_at').order('created_at', { ascending: false }).limit(100);
    if (filter === 'open') query = query.in('status', ['open', 'under_review']);
    const { data, error } = await query;
    if (error) {
      setMessage({ tone: 'error', text: 'تعذّر تحميل الشكاوى.' });
      setLoading(false);
      return;
    }
    const list = (data ?? []) as Complaint[];
    setRows(list);
    const ids = Array.from(new Set(list.map((c) => c.from_user)));
    if (ids.length) {
      const { data: profiles } = await sb.from('users').select('id, name, phone, role').in('id', ids);
      const map: Record<string, UserRow> = {};
      for (const p of profiles ?? []) map[p.id] = p as UserRow;
      setUsers(map);
    }
    setLoading(false);
  }, [filter]);

  useEffect(() => {
    void load();
  }, [load]);

  const update = async (complaint: Complaint, status: Complaint['status']) => {
    const sb = getSupabase();
    if (!sb) return;
    let reply = complaint.admin_reply;
    if (status === 'resolved' || status === 'rejected') {
      const input = window.prompt('رد الدعم (يظهر للمستخدم):', complaint.admin_reply ?? '');
      if (input === null) return;
      reply = input;
    }
    const { data: written, error } = await sb
      .from('complaints')
      .update({ status, admin_reply: reply })
      .eq('id', complaint.id)
      .select('id');
    if (error) {
      setMessage({ tone: 'error', text: `تعذّر التحديث: ${error.message}` });
      return;
    }
    if (!wrote(written)) {
      setMessage({ tone: 'error', text: `تعذّر التحديث: ${NOT_WRITTEN}` });
      return;
    }
    setMessage({ tone: 'ok', text: 'تم تحديث الشكوى' });
    await load();
  };

  return (
    <>
      <PageHead
        title="الشكاوى والرسائل"
        subtitle="مراجعة شكاوى العملاء والكباتن والرد عليها."
        actions={
          <button type="button" className="btn btn-ghost" onClick={() => void load()} disabled={loading}>
            {loading ? 'جارٍ التحديث…' : 'تحديث القائمة'}
          </button>
        }
        meta={
          <Badge tone={rows.length > 0 ? 'warn' : 'neutral'}>
            {rows.length} {filter === 'open' ? 'شكوى مفتوحة' : 'شكوى في السجل'}
          </Badge>
        }
      />
      {message ? <Notice tone={message.tone}>{message.text}</Notice> : null}
      <div className="row" style={{ marginBottom: 12 }}>
        <button className={filter === 'open' ? '' : 'ghost'} onClick={() => setFilter('open')}>
          المفتوحة
        </button>
        <button className={filter === 'all' ? '' : 'ghost'} onClick={() => setFilter('all')}>
          الكل
        </button>
        <div className="spacer" />
      </div>
      <div className="card">
        {loading ? (
          <Loading rows={4} cols={5} />
        ) : rows.length === 0 ? (
          <Empty title={filter === 'open' ? 'مفيش شكاوى مفتوحة' : 'مفيش شكاوى في السجل'} icon="💬">
            {filter === 'open'
              ? 'كل الشكاوى الواردة اتحلّت. اضغط «الكل» لو عايز تراجع السجل.'
              : 'أول شكوى توصل من التطبيق هتظهر هنا.'}
          </Empty>
        ) : (
          <table className="table stack">
            <thead>
              <tr>
                <th>المرسل</th>
                <th>الموضوع</th>
                <th>التفاصيل</th>
                <th>الحالة</th>
                <th>التاريخ</th>
                <th>إجراءات</th>
              </tr>
            </thead>
            <tbody>
              {rows.map((row) => {
                const user = users[row.from_user];
                return (
                  <tr key={row.id}>
                    <td data-label="المرسل">
                      <div>{user?.name ?? '—'}</div>
                      <div style={{ fontSize: 'var(--fs-2xs)', color: 'var(--muted)' }}>
                        {user?.role === 'captain' ? 'كابتن' : 'عميل'} •{' '}
                        <span dir="ltr">{user?.phone ?? ''}</span>
                      </div>
                    </td>
                    <td data-label="الموضوع">{row.subject}</td>
                    <td data-label="التفاصيل" style={{ maxWidth: 340, whiteSpace: 'normal' }}>
                      {row.body}
                      {row.admin_reply ? (
                        <div style={{ marginTop: 6, fontSize: 'var(--fs-xs)', color: 'var(--primary-dark)' }}>
                          الرد: {row.admin_reply}
                        </div>
                      ) : null}
                    </td>
                    <td data-label="الحالة">
                      <Badge
                        tone={
                          row.status === 'resolved'
                            ? 'ok'
                            : row.status === 'rejected'
                              ? 'danger'
                              : 'warn'
                        }
                      >
                        {STATUS_LABEL[row.status]}
                      </Badge>
                    </td>
                    <td data-label="التاريخ" style={{ fontSize: 'var(--fs-xs)' }}>{date(row.created_at)}</td>
                    <td data-label="">
                      <div className="row">
                        <button className="btn btn-sm" onClick={() => void update(row, 'resolved')}>
                          حل
                        </button>
                        <button className="btn btn-sm btn-danger-ghost" onClick={() => void update(row, 'rejected')}>
                          رفض
                        </button>
                      </div>
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        )}
      </div>
    </>
  );
}
