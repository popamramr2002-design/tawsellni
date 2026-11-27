'use client';

import { useCallback, useEffect, useState } from 'react';
import { getSupabase } from '@/lib/supabase';
import { Badge, Empty, Notice, PageHead, date } from '@/components/ui';

type CaptainRow = {
  user_id: string;
  trips_count: number;
  complaints_count: number;
  experience_years: number;
  active: boolean;
  docs_verified: boolean;
  blocked_until: string | null;
  level_id: string | null;
  users: { name: string | null; phone: string | null; rating: number; status: string } | null;
  levels: { name: string; commission_discount: number } | null;
  vehicles: { type: string; brand: string | null; model: string | null; plate: string | null; verified: boolean }[] | null;
};

export default function CaptainsPage() {
  const [rows, setRows] = useState<CaptainRow[]>([]);
  const [loading, setLoading] = useState(true);
  const [message, setMessage] = useState<{ tone: 'ok' | 'error'; text: string } | null>(null);
  const [search, setSearch] = useState('');

  const load = useCallback(async () => {
    const sb = getSupabase();
    if (!sb) return;
    setLoading(true);
    const { data, error } = await sb
      .from('captain_profiles')
      .select(
        'user_id, trips_count, complaints_count, experience_years, active, docs_verified, blocked_until, level_id, users(name, phone, rating, status), levels(name, commission_discount), vehicles(type, brand, model, plate, verified)',
      )
      .order('trips_count', { ascending: false })
      .limit(200);
    if (error) {
      setMessage({ tone: 'error', text: 'تعذّر تحميل الكباتن.' });
      setLoading(false);
      return;
    }
    setRows((data ?? []) as unknown as CaptainRow[]);
    setLoading(false);
  }, []);

  useEffect(() => {
    void load();
  }, [load]);

  const block = async (row: CaptainRow, days: number) => {
    const sb = getSupabase();
    if (!sb) return;
    const until = days > 0 ? new Date(Date.now() + days * 86400000).toISOString() : null;
    const { error } = await sb.from('captain_profiles').update({ blocked_until: until, active: false }).eq('user_id', row.user_id);
    if (error) {
      setMessage({ tone: 'error', text: `تعذّر تنفيذ الحظر: ${error.message}` });
      return;
    }
    setMessage({ tone: 'ok', text: days > 0 ? `تم حظر الكابتن ${days} يوم` : 'تم رفع الحظر' });
    await load();
  };

  const addViolation = async (row: CaptainRow) => {
    const sb = getSupabase();
    if (!sb) return;
    const type = window.prompt('نوع المخالفة:', 'إلغاء متكرر');
    if (!type) return;
    const days = Number(window.prompt('مدة الحظر بالأيام (0 بدون حظر):', '0') ?? '0');
    const { error } = await sb.from('violations').insert({
      captain_id: row.user_id,
      type,
      note: 'مسجّلة من لوحة التحكم',
      block_days: Number.isFinite(days) ? days : 0,
    });
    if (error) {
      setMessage({ tone: 'error', text: `تعذّر تسجيل المخالفة: ${error.message}` });
      return;
    }
    if (days > 0) await block(row, days);
    setMessage({ tone: 'ok', text: 'تم تسجيل المخالفة' });
    await load();
  };

  const visible = rows.filter((row) => {
    const q = search.trim();
    if (!q) return true;
    return (row.users?.name ?? '').includes(q) || (row.users?.phone ?? '').includes(q);
  });

  return (
    <>
      <PageHead title="الكباتن" subtitle="المستويات، الوثائق، الحظر والمخالفات." />
      {message ? <Notice tone={message.tone}>{message.text}</Notice> : null}
      <div className="row" style={{ marginBottom: 12 }}>
        <input
          placeholder="ابحث بالاسم أو رقم الهاتف"
          value={search}
          onChange={(e) => setSearch(e.target.value)}
          style={{ maxWidth: 300 }}
        />
        <div className="spacer" />
        <button className="ghost" onClick={() => void load()}>
          تحديث
        </button>
      </div>
      <div className="card">
        {loading ? (
          <Empty>جارٍ التحميل…</Empty>
        ) : visible.length === 0 ? (
          <Empty>لا يوجد كباتن مطابقون.</Empty>
        ) : (
          <table>
            <thead>
              <tr>
                <th>الكابتن</th>
                <th>المستوى</th>
                <th>الرحلات</th>
                <th>الشكاوى</th>
                <th>المركبة</th>
                <th>الوثائق</th>
                <th>الحالة</th>
                <th>إجراءات</th>
              </tr>
            </thead>
            <tbody>
              {visible.map((row) => {
                const blocked =
                  row.blocked_until !== null && new Date(row.blocked_until) > new Date();
                return (
                  <tr key={row.user_id}>
                    <td>
                      <div>{row.users?.name ?? '—'}</div>
                      <div style={{ fontSize: 11, color: 'var(--muted)', direction: 'ltr' }}>
                        {row.users?.phone ?? row.user_id.slice(0, 8)}
                      </div>
                    </td>
                    <td>
                      {row.levels?.name ?? 'مبتدئ'}
                      <div style={{ fontSize: 11, color: 'var(--muted)' }}>
                        خصم {Number(row.levels?.commission_discount ?? 0)} نقطة
                      </div>
                    </td>
                    <td>{row.trips_count}</td>
                    <td>{row.complaints_count}</td>
                    <td style={{ fontSize: 12 }}>
                      {row.vehicles?.[0]
                        ? `${row.vehicles[0].brand ?? ''} ${row.vehicles[0].model ?? ''} • ${row.vehicles[0].plate ?? ''}`
                        : '—'}
                    </td>
                    <td>
                      {row.docs_verified ? <Badge tone="ok">معتمدة</Badge> : <Badge tone="warn">غير مكتملة</Badge>}
                    </td>
                    <td>
                      {blocked ? (
                        <Badge tone="danger">محظور حتى {date(row.blocked_until)}</Badge>
                      ) : row.active ? (
                        <Badge tone="ok">نشِط</Badge>
                      ) : (
                        <Badge>غير نشِط</Badge>
                      )}
                    </td>
                    <td>
                      <div className="row">
                        <button className="ghost small" onClick={() => void addViolation(row)}>
                          مخالفة
                        </button>
                        {blocked ? (
                          <button className="success small" onClick={() => void block(row, 0)}>
                            رفع الحظر
                          </button>
                        ) : (
                          <button className="danger small" onClick={() => void block(row, 3)}>
                            حظر 3 أيام
                          </button>
                        )}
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
