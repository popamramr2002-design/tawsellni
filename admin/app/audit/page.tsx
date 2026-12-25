'use client';

import { useEffect, useState } from 'react';
import { dateTime } from '@/lib/format';
import { getSupabase } from '@/lib/supabase';
import { Panel, EmptyState, ErrorState, Skeleton, btnCls, ghostCls } from '@/components/kit';
import { Icon } from '@/components/icons';

type AuditRow = {
  id: string;
  action: string;
  entity_type: string;
  entity_id: string | null;
  created_at: string;
  user_id: string | null;
  old_data: unknown;
  new_data: unknown;
};

export default function AuditPage() {
  const [rows, setRows] = useState<AuditRow[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [entity, setEntity] = useState('');
  const [action, setAction] = useState('');

  const load = async () => {
    const sb = getSupabase();
    if (!sb) {
      setError('لم يتم ضبط اتصال Supabase.');
      setLoading(false);
      return;
    }
    setLoading(true);
    setError(null);
    let query = sb
      .from('audit_logs')
      .select('id, action, entity_type, entity_id, created_at, user_id, old_data, new_data')
      .order('created_at', { ascending: false })
      .limit(200);
    if (entity.trim()) query = query.eq('entity_type', entity.trim());
    if (action.trim()) query = query.ilike('action', `%${action.trim()}%`);
    const { data, error: err } = await query;
    if (err) {
      setError(err.message);
      setRows([]);
    } else {
      setRows((data ?? []) as AuditRow[]);
    }
    setLoading(false);
  };

  useEffect(() => {
    void load();
  }, []);

  return (
    <>
      <div className="section-head">
        <div>
          <h1 style={{ margin: 0, fontSize: 'var(--fs-xl)' }}>سجل التدقيق</h1>
          <p>كل تعديل على الإعدادات والبيانات مع من عدّله ووقته.</p>
        </div>
        <button type="button" className={ghostCls} onClick={() => void load()} disabled={loading}>
          <Icon name="chart" size={15} /> تحديث
        </button>
      </div>

      <Panel title="تصفية" description="اكتب نوع السجل أو نوع الإجراء — عربي أو إنجليزي.">
        <div className="row" style={{ gap: 8, flexWrap: 'wrap' }}>
          <input
            className="input"
            placeholder="نوع السجل — مثال: app_settings"
            value={entity}
            onChange={(e) => setEntity(e.target.value)}
            style={{ width: 260 }}
          />
          <input
            className="input"
            placeholder="الإجراء — مثال: update"
            value={action}
            onChange={(e) => setAction(e.target.value)}
            style={{ width: 200 }}
          />
          <button type="button" className={btnCls} onClick={() => void load()} disabled={loading}>
            بحث
          </button>
        </div>
      </Panel>

      {error ? <ErrorState message={error} onRetry={() => void load()} /> : null}
      {loading ? <Skeleton className="h-24 w-full" /> : null}
      {!loading && !error && rows.length === 0 ? (
        <EmptyState title="لا توجد سجلات" message="سيظهر هنا كل تعديل مع من عدّله ووقته." />
      ) : null}

      {!loading && !error && rows.length > 0 ? (
        <Panel title="السجلات" description={`${rows.length} سجل.`}>
          <div className="table-wrap">
          <table>
            <thead>
              <tr>
                <th>الوقت</th>
                <th>الإجراء</th>
                <th>الجدول</th>
                <th>المعرّف</th>
                <th>المستخدم</th>
              </tr>
            </thead>
            <tbody>
              {rows.map((row) => (
                <tr key={row.id}>
                  <td>{dateTime(row.created_at)}</td>
                  <td style={{ fontFamily: 'monospace', fontSize: 'var(--fs-2xs)', direction: 'ltr' }}>{row.action.toLowerCase()}</td>
                  <td style={{ fontFamily: 'monospace', fontSize: 'var(--fs-2xs)', direction: 'ltr' }}>{row.entity_type}</td>
                  <td style={{ fontFamily: 'monospace', fontSize: 'var(--fs-2xs)', direction: 'ltr' }}>{row.entity_id ?? '—'}</td>
                  <td style={{ direction: 'ltr', fontSize: 'var(--fs-2xs)' }}>{row.user_id ? row.user_id.slice(0, 8) : 'النظام'}</td>
                </tr>
              ))}
            </tbody>
          </table>
          </div>
        </Panel>
      ) : null}
    </>
  );
}
