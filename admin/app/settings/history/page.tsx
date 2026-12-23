'use client';

import { useCallback, useEffect, useMemo, useState } from 'react';
import { dateTime } from '@/lib/format';
import { getSupabase } from '@/lib/supabase';

type HistoryRow = {
  id: string;
  key: string;
  old_value: unknown;
  new_value: unknown;
  changed_by: string | null;
  changed_at: string;
  note: string | null;
};

type SettingRow = { key: string; label_ar: string | null; value_type: string };

export default function SettingsHistoryPage() {
  const [rows, setRows] = useState<HistoryRow[]>([]);
  const [settings, setSettings] = useState<SettingRow[]>([]);
  const [loading, setLoading] = useState(true);
  const [filterKey, setFilterKey] = useState('');
  const [filterUser, setFilterUser] = useState('');
  const [filterDate, setFilterDate] = useState('');

  const load = useCallback(async () => {
    const sb = getSupabase();
    if (!sb) return;
    setLoading(true);
    const { data: h } = await sb
      .from('app_settings_history')
      .select('id, key, old_value, new_value, changed_by, changed_at, note')
      .order('changed_at', { ascending: false })
      .limit(200);
    const { data: s } = await sb
      .from('app_settings')
      .select('key, label_ar, value_type');
    setRows((h ?? []) as HistoryRow[]);
    setSettings((s ?? []) as SettingRow[]);
    setLoading(false);
  }, []);

  useEffect(() => { void load(); }, [load]);

  const labelOf = (key: string) => settings.find((s) => s.key === key)?.label_ar ?? key;

  const filtered = useMemo(() => {
    return rows.filter((r) => {
      if (filterKey && r.key !== filterKey) return false;
      if (filterUser && !(r.changed_by ?? '').toLowerCase().includes(filterUser.toLowerCase())) return false;
      if (filterDate) {
        const d = new Date(r.changed_at).toISOString().slice(0, 10);
        if (d !== filterDate) return false;
      }
      return true;
    });
  }, [rows, filterKey, filterUser, filterDate]);

  if (loading) return <p style={{ padding: 24 }}>جارٍ تحميل السجل…</p>;

  return (
    <div style={{ padding: 24, direction: 'rtl' }}>
      <h1 style={{ fontSize: 'var(--fs-lg)', margin: '0 0 16px' }}>سجل التغييرات</h1>

      <div style={{ display: 'flex', gap: 12, marginBottom: 16, flexWrap: 'wrap' }}>
        <select value={filterKey} onChange={(e) => setFilterKey(e.target.value)} style={{ padding: 8, borderRadius: 8, border: '1px solid var(--border)', fontSize: 'var(--fs-sm)' }}>
          <option value="">كل الإعدادات</option>
          {settings.map((s) => <option key={s.key} value={s.key}>{s.label_ar ?? s.key}</option>)}
        </select>
        <input
          placeholder="المستخدم"
          value={filterUser}
          onChange={(e) => setFilterUser(e.target.value)}
          style={{ padding: 8, borderRadius: 8, border: '1px solid var(--border)', fontSize: 'var(--fs-sm)' }}
        />
        <input
          type="date"
          value={filterDate}
          onChange={(e) => setFilterDate(e.target.value)}
          style={{ padding: 8, borderRadius: 8, border: '1px solid var(--border)', fontSize: 'var(--fs-sm)' }}
        />
      </div>

      <div style={{ overflowX: 'auto' }}>
      <table style={{ width: '100%', borderCollapse: 'collapse', fontSize: 'var(--fs-xs)', minWidth: 600 }}>
        <thead>
          <tr>
            <th style={{ textAlign: 'right', padding: 8 }}>الوقت</th>
            <th style={{ textAlign: 'right', padding: 8 }}>الإعداد</th>
            <th style={{ textAlign: 'right', padding: 8 }}>قديم</th>
            <th style={{ textAlign: 'right', padding: 8 }}>جديد</th>
            <th style={{ textAlign: 'right', padding: 8 }}>المستخدم</th>
          </tr>
        </thead>
        <tbody>
          {filtered.map((h) => (
            <tr key={h.id} style={{ borderTop: '1px solid #eee' }}>
              <td style={{ padding: 8 }}>{dateTime(h.changed_at)}</td>
              <td style={{ padding: 8 }}>{labelOf(h.key)}</td>
              <td style={{ padding: 8 }}><code>{JSON.stringify(h.old_value)}</code></td>
              <td style={{ padding: 8 }}><code>{JSON.stringify(h.new_value)}</code></td>
              <td style={{ padding: 8 }}>{h.changed_by ?? '—'}</td>
            </tr>
          ))}
        </tbody>
      </table>
      </div>
      {filtered.length === 0 ? <p style={{ marginTop: 12, color: '#888' }}>لا توجد سجلات.</p> : null}
    </div>
  );
}
