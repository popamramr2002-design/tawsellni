'use client';

import { useCallback, useEffect, useMemo, useState } from 'react';
import { getSupabase } from '@/lib/supabase';
import { Badge, Empty, Notice, PageHead, date } from '@/components/ui';

type Verification = {
  id: string;
  user_id: string;
  role: 'rider' | 'captain' | string;
  declared_gender: 'male' | 'female' | string;
  id_front_path: string | null;
  id_back_path: string | null;
  selfie_path: string | null;
  status: 'missing' | 'pending' | 'approved' | 'rejected' | string;
  reject_reason: string | null;
  created_at: string;
  reviewed_at: string | null;
};

type Person = {
  id: string;
  name: string | null;
  phone: string | null;
  gender: string | null;
  gender_verified: boolean | null;
};

const GENDER_LABELS: Record<string, string> = { male: 'ذكر', female: 'أنثى' };

export default function VerificationsPage() {
  const [rows, setRows] = useState<Verification[]>([]);
  const [people, setPeople] = useState<Record<string, Person>>({});
  const [filter, setFilter] = useState<'pending' | 'approved' | 'rejected' | 'all'>('pending');
  const [loading, setLoading] = useState(true);
  const [message, setMessage] = useState<{ tone: 'ok' | 'error'; text: string } | null>(null);

  const load = useCallback(async () => {
    const sb = getSupabase();
    if (!sb) {
      setLoading(false);
      setMessage({ tone: 'error', text: 'إعدادات Supabase غير مهيّأة في لوحة الإدارة.' });
      return;
    }
    setLoading(true);
    let query = sb
      .from('gender_verifications')
      .select(
        'id, user_id, role, declared_gender, id_front_path, id_back_path, selfie_path, status, reject_reason, created_at, reviewed_at',
      )
      .order('created_at', { ascending: false })
      .limit(200);
    if (filter !== 'all') query = query.eq('status', filter);
    const { data, error } = await query;
    if (error) {
      setLoading(false);
      setMessage({
        tone: 'error',
        text: error.message.includes('does not exist')
          ? 'جدول توثيق الجنس غير موجود بعد — طبّق الترحيل 20261215_gender_verification.sql.'
          : `تعذّر تحميل الطلبات: ${error.message}`,
      });
      return;
    }
    const list = (data ?? []) as Verification[];
    setRows(list);

    const ids = Array.from(new Set(list.map((row) => row.user_id)));
    if (ids.length > 0) {
      const { data: users } = await sb
        .from('users')
        .select('id, name, phone, gender, gender_verified')
        .in('id', ids);
      const map: Record<string, Person> = {};
      for (const user of (users ?? []) as Person[]) map[user.id] = user;
      setPeople(map);
    } else {
      setPeople({});
    }
    setLoading(false);
  }, [filter]);

  useEffect(() => {
    void load();
  }, [load]);

  const counts = useMemo(() => {
    const result = { pending: 0, approved: 0, rejected: 0 };
    for (const row of rows) {
      if (row.status === 'pending') result.pending++;
      if (row.status === 'approved') result.approved++;
      if (row.status === 'rejected') result.rejected++;
    }
    return result;
  }, [rows]);

  const preview = async (path: string | null) => {
    const sb = getSupabase();
    if (!sb || !path) return;
    if (path.startsWith('demo/')) {
      setMessage({ tone: 'error', text: 'ملف تجريبي بدون محتوى فعلي.' });
      return;
    }
    const { data, error } = await sb.storage.from('documents').createSignedUrl(path, 300);
    if (error || !data?.signedUrl) {
      setMessage({ tone: 'error', text: 'تعذّر إنشاء رابط معاينة موقّع.' });
      return;
    }
    window.open(data.signedUrl, '_blank', 'noopener');
  };

  const review = async (row: Verification, status: 'approved' | 'rejected') => {
    const sb = getSupabase();
    if (!sb) return;
    let reason: string | null = null;
    let verifiedGender: string | null = null;
    if (status === 'approved') {
      const answer = window.prompt(
        'النوع الموثّق من بطاقة الرقم القومي (female = أنثى، male = ذكر):',
        row.declared_gender,
      );
      if (answer === null) return;
      if (answer !== 'female' && answer !== 'male') {
        setMessage({ tone: 'error', text: 'اكتب female أو male فقط.' });
        return;
      }
      verifiedGender = answer;
    } else {
      reason = window.prompt('سبب الرفض (سيظهر للمستخدم):', 'الصورة غير واضحة');
      if (reason === null) return;
    }
    const { error } = await sb.rpc('review_gender_verification', {
      p_verification: row.id,
      p_status: status,
      p_reason: reason,
      p_verified_gender: verifiedGender,
    });
    if (error) {
      setMessage({ tone: 'error', text: `تعذّر تحديث الطلب: ${error.message}` });
      return;
    }
    setMessage({
      tone: 'ok',
      text:
        status === 'approved'
          ? row.role === 'captain' && verifiedGender === 'female'
            ? 'تم توثيق الطلب وتأكيد السائقة.'
            : 'تم توثيق الطلب.'
          : 'تم رفض الطلب.',
    });
    await load();
  };

  return (
    <>
      <PageHead
        title="توثيق الجنس"
        subtitle="طلبات توثيق الجنس من الركاب والكباتن: راجع صورة بطاقة الرقم القومي ثم اعتمد أو ارفض. الاعتماد يفعّل «سائقات فقط» للراكبة ويؤكد السائقة للكابتن."
      />
      {message ? <Notice tone={message.tone}>{message.text}</Notice> : null}
      <div className="row" style={{ marginBottom: 12 }}>
        {(['pending', 'approved', 'rejected', 'all'] as const).map((key) => (
          <button
            key={key}
            className={filter === key ? '' : 'ghost'}
            onClick={() => setFilter(key)}
            style={{ padding: '6px 14px' }}
          >
            {key === 'pending'
              ? `قيد المراجعة${filter === key ? ` (${counts.pending})` : ''}`
              : key === 'approved'
                ? 'موثّقة'
                : key === 'rejected'
                  ? 'مرفوضة'
                  : 'الكل'}
          </button>
        ))}
        <div className="spacer" />
        <button className="ghost" onClick={() => void load()}>
          تحديث
        </button>
      </div>
      <div className="card">
        {loading ? (
          <Empty>جارٍ التحميل…</Empty>
        ) : rows.length === 0 ? (
          <Empty>لا توجد طلبات في هذه الحالة.</Empty>
        ) : (
          <table>
            <thead>
              <tr>
                <th>المستخدم</th>
                <th>الدور</th>
                <th>النوع المطلوب</th>
                <th>الصور</th>
                <th>الحالة</th>
                <th>أُرسل</th>
                <th>إجراءات</th>
              </tr>
            </thead>
            <tbody>
              {rows.map((row) => {
                const person = people[row.user_id];
                const expired = false;
                return (
                  <tr key={row.id}>
                    <td>
                      <div style={{ fontWeight: 600 }}>{person?.name ?? 'مستخدم'}</div>
                      <div style={{ fontSize: 12, color: 'var(--muted)', direction: 'ltr' }}>
                        {person?.phone ?? row.user_id.slice(0, 8)}
                      </div>
                    </td>
                    <td>
                      <Badge tone={row.role === 'captain' ? 'ok' : 'warn'}>
                        {row.role === 'captain' ? 'كابتن' : 'راكب'}
                      </Badge>
                    </td>
                    <td>
                      {GENDER_LABELS[row.declared_gender] ?? row.declared_gender}
                      {person?.gender_verified ? (
                        <Badge tone="ok">موثّق</Badge>
                      ) : null}
                    </td>
                    <td>
                      <div className="row">
                        <button className="ghost small" disabled={!row.id_front_path} onClick={() => void preview(row.id_front_path)}>
                          أمامي
                        </button>
                        <button className="ghost small" disabled={!row.id_back_path} onClick={() => void preview(row.id_back_path)}>
                          خلفي
                        </button>
                        {row.selfie_path ? (
                          <button className="ghost small" onClick={() => void preview(row.selfie_path)}>
                            سيلفي
                          </button>
                        ) : null}
                      </div>
                      {expired ? <span /> : null}
                    </td>
                    <td>
                      <Badge
                        tone={
                          row.status === 'approved'
                            ? 'ok'
                            : row.status === 'rejected'
                              ? 'danger'
                              : 'warn'
                        }
                      >
                        {row.status === 'approved'
                          ? 'موثّق'
                          : row.status === 'rejected'
                            ? 'مرفوض'
                            : 'قيد المراجعة'}
                      </Badge>
                      {row.reject_reason ? (
                        <div style={{ fontSize: 11, color: 'var(--danger)' }}>{row.reject_reason}</div>
                      ) : null}
                    </td>
                    <td style={{ fontSize: 12 }}>{date(row.created_at)}</td>
                    <td>
                      <div className="row">
                        <button className="success small" onClick={() => void review(row, 'approved')}>
                          اعتماد
                        </button>
                        <button className="danger small" onClick={() => void review(row, 'rejected')}>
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
