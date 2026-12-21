'use client';

import { useCallback, useEffect, useMemo, useState } from 'react';
import { useRouter, useSearchParams } from 'next/navigation';
import { getSupabase } from '@/lib/supabase';

type SettingRow = {
  key: string;
  value: unknown;
  value_type: string;
  category: string;
  label_ar: string | null;
  description_ar: string | null;
  min_value: number | null;
  max_value: number | null;
  is_public: boolean;
  updated_at: string;
  updated_by: string | null;
};

type HistoryRow = {
  id: string;
  key: string;
  old_value: unknown;
  new_value: unknown;
  changed_by: string | null;
  changed_at: string;
  note: string | null;
};

const CATEGORIES: { key: string; label: string }[] = [
  { key: 'commission', label: 'العمولة' },
  { key: 'pricing', label: 'التسعير' },
  { key: 'cancellation', label: 'الإلغاء' },
  { key: 'wallet', label: 'المحفظة' },
  { key: 'dispatch', label: 'التوزيع' },
  { key: 'captain', label: 'الكابتن' },
  { key: 'insurance', label: 'التأمين' },
  { key: 'payment', label: 'الدفع' },
  { key: 'food', label: 'الأكل البيتي' },
  { key: 'tutoring', label: 'الدروس' },
  { key: 'trip', label: 'الرحلة' },
  { key: 'refund', label: 'الاسترداد' },
  { key: 'general', label: 'عام' },
];

const DEFAULTS: Record<string, unknown> = {
  commission_delivery: 12,
  commission_rides: 10,
  commission_craftsman: 8,
  commission_tutoring: 10,
  commission_food: 15,
  base_fare: 1000,
  price_per_km: 500,
  price_per_min: 100,
  min_fare: 2000,
  peak_multiplier: 1.25,
  peak_start_hour: 7,
  peak_end_hour: 10,
  vehicle_class_multiplier: 1,
  service_fee: 0,
  free_cancel_minutes: 5,
  cancel_fee: 0,
  min_withdrawal: 200,
  max_withdrawal_daily: 5000,
  offer_countdown_seconds: 25,
  redistribution_count: 3,
  max_dispatch_distance_km: 10,
  captain_location_validity_seconds: 60,
  min_rating_to_receive: 4,
  insurance_required: false,
  insurance_min_trips: 50,
  insurance_paid_by: 'platform',
  deposit_pct: 20,
  deposit_min: 5000,
  deposit_max: 50000,
  food_delivery_minutes: 45,
  default_lessons: 1,
  captain_ready_minutes_before: 15,
  wait_at_door_minutes: 5,
  payout_delay_days: 7,
  refund_policy_no_show: 'credit',
  payment_mode_delivery: 'full',
  payment_mode_rides: 'full',
  payment_mode_craftsman: 'full',
  payment_mode_tutoring: 'full',
  payment_mode_food: 'full',
};

function unitOf(vt: string, key: string): string {
  if (vt === 'percentage') return '%';
  if (vt === 'duration_seconds') return 'ثانية';
  if (vt === 'money') return 'ج.م';
  if (vt === 'boolean' || vt === 'string' || vt === 'json') return '';
  return 'عدد';
}

function toNumber(v: unknown): number | null {
  if (typeof v === 'number') return v;
  if (typeof v === 'string') {
    const n = Number(v.replace(/^"|"$/g, ''));
    return Number.isFinite(n) ? n : null;
  }
  return null;
}

function fmt(v: unknown, vt: string): string {
  if (vt === 'boolean') return v ? 'نعم' : 'لا';
  if (vt === 'json') return JSON.stringify(v);
  if (v === null || v === undefined) return '—';
  return String(v);
}

export default function AppSettingsPage() {
  const router = useRouter();
  const searchParams = useSearchParams();
  const sectionParam = searchParams.get('section') || 'commission';

  const [rows, setRows] = useState<SettingRow[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [message, setMessage] = useState<string | null>(null);

  // drafts: key -> string
  const [drafts, setDrafts] = useState<Record<string, string>>({});
  const [errors, setErrors] = useState<Record<string, string>>({});

  const [search, setSearch] = useState('');
  const [activeSection, setActiveSection] = useState(sectionParam);
  const [busy, setBusy] = useState(false);

  // modal confirm
  const [confirmKey, setConfirmKey] = useState<string | null>(null);
  const [confirmOld, setConfirmOld] = useState<unknown>(null);
  const [confirmNew, setConfirmNew] = useState<unknown>(null);

  // history
  const [historyKey, setHistoryKey] = useState<string | null>(null);
  const [history, setHistory] = useState<HistoryRow[]>([]);

  const load = useCallback(async () => {
    const sb = getSupabase();
    if (!sb) return;
    setLoading(true);
    const { data, error: err } = await sb
      .from('app_settings')
      .select('key, value, value_type, category, label_ar, description_ar, min_value, max_value, is_public, updated_at, updated_by')
      .order('category', { ascending: true })
      .order('key', { ascending: true });
    if (err) setError('تعذّر تحميل الإعدادات. حاول مرة أخرى.');
    else {
      setRows((data ?? []) as SettingRow[]);
      setError(null);
    }
    setLoading(false);
  }, []);

  useEffect(() => { void load(); }, [load]);

  useEffect(() => {
    const s = searchParams.get('section');
    if (s) setActiveSection(s);
  }, [searchParams]);

  const setSection = (s: string) => {
    setActiveSection(s);
    const params = new URLSearchParams(searchParams.toString());
    params.set('section', s);
    router.replace(`/settings/app?${params.toString()}`);
  };

  const rowByKey = useMemo(() => {
    const m = new Map<string, SettingRow>();
    rows.forEach((r) => m.set(r.key, r));
    return m;
  }, [rows]);

  const grouped = useMemo(() => {
    const g: Record<string, SettingRow[]> = {};
    for (const r of rows) {
      const c = r.category || 'general';
      (g[c] ??= []).push(r);
    }
    return g;
  }, [rows]);

  const filteredRows = useMemo(() => {
    const q = search.trim().toLowerCase();
    if (!q) return null;
    return rows.filter((r) => {
      const name = (r.label_ar ?? r.key).toLowerCase();
      return name.includes(q) || r.key.toLowerCase().includes(q);
    });
  }, [rows, search]);

  // when searching, jump to first match's section
  useEffect(() => {
    if (filteredRows && filteredRows.length > 0) {
      const sec = filteredRows[0].category || 'general';
      if (sec !== activeSection) setSection(sec);
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [search]);

  const displayRows = useMemo(() => {
    const base = grouped[activeSection] ?? [];
    if (!search.trim()) return base;
    const q = search.trim().toLowerCase();
    return base.filter((r) => {
      const name = (r.label_ar ?? r.key).toLowerCase();
      return name.includes(q) || r.key.toLowerCase().includes(q);
    });
  }, [grouped, activeSection, search]);

  const isModified = (row: SettingRow): boolean => {
    const d = DEFAULTS[row.key];
    if (d === undefined) return false;
    if (typeof d === 'number') return Number(row.value) !== d;
    if (typeof d === 'boolean') return Boolean(row.value) !== d;
    return JSON.stringify(d) !== JSON.stringify(row.value);
  };

  const validate = (row: SettingRow, val: string): string | null => {
    const vt = row.value_type;
    if (vt === 'number' || vt === 'percentage' || vt === 'money' || vt === 'duration_seconds') {
      const n = Number(val);
      if (!Number.isFinite(n)) return 'يجب إدخال رقم صالح.';
      if (row.min_value != null && n < row.min_value) return `القيمة يجب أن تكون ${row.min_value} أو أكثر.`;
      if (row.max_value != null && n > row.max_value) return `القيمة يجب أن تكون ${row.max_value} أو أقل.`;
      return null;
    }
    if (vt === 'json') {
      try { JSON.parse(val); } catch { return 'JSON غير صالح.'; }
      return null;
    }
    return null;
  };

  const getDraft = (row: SettingRow): string => {
    if (drafts[row.key] !== undefined) return drafts[row.key];
    if (row.value_type === 'boolean') return row.value ? 'true' : 'false';
    if (typeof row.value === 'string') return row.value.replace(/^"|"$/g, '');
    if (row.value_type === 'json') return JSON.stringify(row.value);
    return String(row.value ?? '');
  };

  const setDraft = (key: string, v: string) => {
    setDrafts((p) => ({ ...p, [key]: v }));
    const row = rowByKey.get(key);
    if (row) {
      const e = validate(row, v);
      setErrors((p) => {
        const n = { ...p };
        if (e) n[key] = e; else delete n[key];
        return n;
      });
    }
  };

  const changedKeys = useMemo(() => {
    return displayRows.filter((row) => {
      const d = getDraft(row);
      const original = row.value_type === 'boolean'
        ? (row.value ? 'true' : 'false')
        : row.value_type === 'json'
        ? JSON.stringify(row.value)
        : typeof row.value === 'string' ? row.value.replace(/^"|"$/g, '') : String(row.value ?? '');
      return d !== original;
    }).map((r) => r.key);
  }, [displayRows, drafts]);

  const hasErrors = changedKeys.some((k) => errors[k]);

  const requestSave = (row: SettingRow) => {
    const val = getDraft(row);
    const e = validate(row, val);
    if (e) {
      setErrors((p) => ({ ...p, [row.key]: e }));
      return;
    }
    let parsed: unknown;
    const vt = row.value_type;
    if (vt === 'number' || vt === 'percentage' || vt === 'money' || vt === 'duration_seconds') {
      parsed = Number(val);
    } else if (vt === 'boolean') {
      parsed = val === 'true';
    } else if (vt === 'string') {
      parsed = val;
    } else {
      try { parsed = JSON.parse(val); } catch { return; }
    }
    const original = row.value;
    setConfirmKey(row.key);
    setConfirmOld(original);
    setConfirmNew(parsed);
  };

  const doSave = async () => {
    if (!confirmKey) return;
    const row = rowByKey.get(confirmKey);
    if (!row) return;
    const sb = getSupabase();
    if (!sb) return;
    setBusy(true);
    const { error: err } = await sb.rpc('admin_update_setting', { p_key: confirmKey, p_value: confirmNew });
    setBusy(false);
    setConfirmKey(null);
    if (err) {
      setMessage('تعذّر الحفظ. حاول مرة أخرى.');
      return;
    }
    setMessage(`تم حفظ «${row.label_ar ?? row.key}»`);
    setDrafts((p) => { const n = { ...p }; delete n[confirmKey]; return n; });
    void load();
  };

  const saveAll = () => {
    // save first changed valid row's confirmation? We'll confirm per change not bulk; instead open confirm for first
    if (changedKeys.length === 0) return;
    const first = rowByKey.get(changedKeys[0]);
    if (first) requestSave(first);
  };

  const revertToDefault = async (key: string) => {
    const row = rowByKey.get(key);
    if (!row) return;
    const def = DEFAULTS[key];
    if (def === undefined) return;
    setDrafts((p) => ({ ...p, [key]: String(def) }));
  };

  const revertHistory = async (key: string, historyId: string) => {
    const sb = getSupabase();
    if (!sb) return;
    if (!window.confirm('الرجوع إلى القيمة القديمة؟')) return;
    setBusy(true);
    const { error: err } = await sb.rpc('revert_setting', { p_key: key, p_history_id: historyId });
    setBusy(false);
    if (err) { setMessage('تعذّر الرجوع. حاول مرة أخرى.'); return; }
    setMessage('تم الرجوع');
    void load();
    if (historyKey === key) void loadHistory(key);
  };

  const loadHistory = async (key: string) => {
    const sb = getSupabase();
    if (!sb) return;
    setHistoryKey(key);
    const { data } = await sb
      .from('app_settings_history')
      .select('id, key, old_value, new_value, changed_by, changed_at, note')
      .eq('key', key)
      .order('changed_at', { ascending: false })
      .limit(20);
    setHistory((data ?? []) as HistoryRow[]);
  };

  if (loading) return <p style={{ padding: 24 }}>جارٍ تحميل الإعدادات…</p>;
  if (error) return <p style={{ padding: 24, color: '#E5484D' }}>{error}</p>;

  const activeLabel = CATEGORIES.find((c) => c.key === activeSection)?.label ?? activeSection;

  return (
    <div className="settings-layout" style={{ display: 'flex', minHeight: '100vh', direction: 'rtl' }}>
      <style>{`
        @media (max-width: 900px) {
          .settings-layout { flex-direction: column; }
          .settings-sidebar { position: static !important; width: 100% !important; height: auto !important; border-left: none !important; border-bottom: 1px solid #E5E0D8; }
          .settings-main { margin-right: 0 !important; max-width: 100% !important; }
        }
        @media (max-width: 640px) {
          .settings-row { flex-direction: column !important; }
          .settings-row > div { min-width: 0 !important; }
        }
      `}</style>
      {/* Sidebar */}
      <aside className="settings-sidebar" style={{
        width: 260, position: 'fixed', top: 0, right: 0, bottom: 0,
        background: '#F7F5F2', borderLeft: '1px solid #E5E0D8',
        padding: 16, overflowY: 'auto', zIndex: 10,
      }}>
        <h2 style={{ fontSize: 16, margin: '0 0 12px' }}>الأقسام</h2>
        <input
          type="search"
          placeholder="بحث..."
          value={search}
          onChange={(e) => setSearch(e.target.value)}
          style={{ width: '100%', padding: 8, borderRadius: 8, border: '1px solid #D9D3C8', marginBottom: 12, fontSize: 13 }}
        />
        <nav style={{ display: 'grid', gap: 4 }}>
          {CATEGORIES.map((c) => {
            const count = (grouped[c.key] ?? []).length;
            if (count === 0) return null;
            const active = c.key === activeSection;
            return (
              <button
                key={c.key}
                onClick={() => setSection(c.key)}
                style={{
                  textAlign: 'right', padding: '8px 10px', borderRadius: 8, border: 'none',
                  background: active ? '#E8DFD3' : 'transparent',
                  color: active ? '#7A3B1E' : '#333',
                  fontWeight: active ? 700 : 500, cursor: 'pointer', fontSize: 13,
                  display: 'flex', justifyContent: 'space-between',
                }}
              >
                <span>{c.label}</span>
                <span style={{ fontSize: 11, color: '#888' }}>{count}</span>
              </button>
            );
          })}
        </nav>
        <div style={{ marginTop: 16, borderTop: '1px solid #E5E0D8', paddingTop: 12 }}>
          <a href="/settings/history" style={{ color: '#7A3B1E', fontWeight: 600, fontSize: 13, textDecoration: 'none' }}>
            سجل التغييرات
          </a>
        </div>
      </aside>

      {/* Content */}
      <main className="settings-main" style={{ marginRight: 260, flex: 1, padding: 24, maxWidth: 900 }}>
        <h1 style={{ fontSize: 20, margin: '0 0 4px' }}>الإعدادات</h1>
        <h2 style={{ fontSize: 16, margin: '0 0 16px', color: '#555' }}>{activeLabel}</h2>

        {message ? <p style={{ color: '#20C08B', marginBottom: 12 }}>{message}</p> : null}

        {/* Save bar */}
        <div style={{ display: 'flex', alignItems: 'center', gap: 12, marginBottom: 16, flexWrap: 'wrap' }}>
          <button
            onClick={saveAll}
            disabled={changedKeys.length === 0 || hasErrors || busy}
            style={{ padding: '8px 16px', borderRadius: 8, border: 'none', background: '#7A3B1E', color: '#fff', fontWeight: 600, cursor: 'pointer', opacity: (changedKeys.length === 0 || hasErrors) ? 0.5 : 1 }}
          >
            حفظ التعديلات
          </button>
          {changedKeys.length > 0 ? (
            <span style={{ fontSize: 12, color: '#888' }}>فيه {changedKeys.length} تغييرات مش محفوظة</span>
          ) : null}
        </div>

        <div style={{ display: 'grid', gap: 12 }}>
          {displayRows.map((row) => {
            const draft = getDraft(row);
            const err = errors[row.key];
            const modified = isModified(row);
            const changed = changedKeys.includes(row.key);
            const vt = row.value_type;
            const unit = unitOf(vt, row.key);
            return (
              <div key={row.key} style={{ background: '#fff', borderRadius: 12, padding: 16, border: '1px solid #E5E0D8' }}>
                <div className="settings-row" style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'flex-start', gap: 12, flexWrap: 'wrap' }}>
                  <div style={{ flex: 1, minWidth: 200 }}>
                    <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
                      <span style={{ fontSize: 14, fontWeight: 600 }}>{row.label_ar ?? row.key}</span>
                      {modified ? (
                        <span style={{ fontSize: 10, background: '#FDECEA', color: '#C0392B', padding: '2px 6px', borderRadius: 4 }}>معدّل</span>
                      ) : null}
                      {modified ? (
                        <button
                          onClick={() => revertToDefault(row.key)}
                          style={{ fontSize: 11, color: '#7A3B1E', background: 'none', border: 'none', cursor: 'pointer', textDecoration: 'underline' }}
                        >
                          رجوع للافتراضي
                        </button>
                      ) : null}
                    </div>
                    {row.description_ar ? (
                      <div style={{ fontSize: 12, color: '#64798b', marginTop: 2 }}>{row.description_ar}</div>
                    ) : null}
                  </div>

                  <div style={{ display: 'flex', flexDirection: 'column', alignItems: 'flex-end', gap: 4, minWidth: 160 }}>
                    {vt === 'boolean' ? (
                      <label style={{ display: 'flex', alignItems: 'center', gap: 6, fontSize: 13 }}>
                        <input
                          type="checkbox"
                          checked={draft === 'true'}
                          onChange={(e) => setDraft(row.key, e.target.checked ? 'true' : 'false')}
                        />
                        {draft === 'true' ? 'مفعّل' : 'معطّل'}
                      </label>
                    ) : vt === 'json' ? (
                      <textarea
                        value={draft}
                        onChange={(e) => setDraft(row.key, e.target.value)}
                        style={{ width: 220, minHeight: 60, padding: 6, borderRadius: 6, border: err ? '1px solid #E5484D' : '1px solid #D9D3C8', fontSize: 12, fontFamily: 'monospace' }}
                        dir="ltr"
                      />
                    ) : (
                      <div style={{ display: 'flex', alignItems: 'center', gap: 4 }}>
                        <input
                          type="text"
                          value={draft}
                          onChange={(e) => setDraft(row.key, e.target.value)}
                          style={{
                            width: 120, padding: 6, borderRadius: 6, fontSize: 13,
                            border: err ? '1px solid #E5484D' : '1px solid #D9D3C8',
                            textAlign: 'left',
                          }}
                          dir="ltr"
                        />
                        {unit ? <span style={{ fontSize: 12, color: '#555' }}>{unit}</span> : null}
                      </div>
                    )}
                    {err ? <span style={{ fontSize: 11, color: '#E5484D' }}>{err}</span> : null}
                    {!err && (row.min_value != null || row.max_value != null) ? (
                      <span style={{ fontSize: 11, color: '#888' }}>
                        من {row.min_value ?? '—'} إلى {row.max_value ?? '—'} {unit}
                      </span>
                    ) : null}
                  </div>
                </div>

                <div style={{ marginTop: 8, display: 'flex', gap: 8 }}>
                  <button
                    onClick={() => requestSave(row)}
                    disabled={!changed || !!err || busy}
                    style={{ fontSize: 12, padding: '4px 10px', borderRadius: 6, border: '1px solid #7A3B1E', background: '#fff', color: '#7A3B1E', cursor: 'pointer', opacity: (!changed || !!err) ? 0.4 : 1 }}
                  >
                    حفظ
                  </button>
                  <button
                    onClick={() => void loadHistory(row.key)}
                    style={{ fontSize: 12, padding: '4px 10px', borderRadius: 6, border: '1px solid #D9D3C8', background: '#fff', color: '#555', cursor: 'pointer' }}
                  >
                    سجل
                  </button>
                </div>

                {historyKey === row.key ? (
                  <div style={{ marginTop: 12, borderTop: '1px solid #eee', paddingTop: 8 }}>
                    {history.length === 0 ? <p style={{ fontSize: 12 }}>لا توجد تغييرات.</p> : (
                      <table style={{ width: '100%', borderCollapse: 'collapse', fontSize: 11 }}>
                        <thead>
                          <tr>
                            <th style={{ textAlign: 'right', padding: 4 }}>الوقت</th>
                            <th style={{ textAlign: 'right', padding: 4 }}>قديم</th>
                            <th style={{ textAlign: 'right', padding: 4 }}>جديد</th>
                            <th style={{ textAlign: 'right', padding: 4 }}>إجراء</th>
                          </tr>
                        </thead>
                        <tbody>
                          {history.map((h) => (
                            <tr key={h.id} style={{ borderTop: '1px solid #eee' }}>
                              <td style={{ padding: 4 }}>{new Date(h.changed_at).toLocaleString('ar-EG')}</td>
                              <td style={{ padding: 4 }}><code>{fmt(h.old_value, row.value_type)}</code></td>
                              <td style={{ padding: 4 }}><code>{fmt(h.new_value, row.value_type)}</code></td>
                              <td style={{ padding: 4 }}>
                                {h.old_value != null ? (
                                  <button onClick={() => void revertHistory(row.key, h.id)} disabled={busy} style={{ fontSize: 11 }}>رجوع</button>
                                ) : null}
                              </td>
                            </tr>
                          ))}
                        </tbody>
                      </table>
                    )}
                  </div>
                ) : null}
              </div>
            );
          })}
        </div>
      </main>

      {/* Confirm modal */}
      {confirmKey ? (
        <div style={{ position: 'fixed', inset: 0, background: 'rgba(0,0,0,0.4)', display: 'flex', alignItems: 'center', justifyContent: 'center', zIndex: 50 }}>
          <div style={{ background: '#fff', borderRadius: 12, padding: 24, maxWidth: 420, width: '90%', direction: 'rtl' }}>
            <h3 style={{ margin: '0 0 12px', fontSize: 16 }}>تأكيد التغيير</h3>
            <p style={{ fontSize: 14, lineHeight: 1.6 }}>
              ستغيّر «{rowByKey.get(confirmKey)?.label_ar ?? confirmKey}» من {fmt(confirmOld, rowByKey.get(confirmKey)?.value_type ?? "")} إلى {fmt(confirmNew, rowByKey.get(confirmKey)?.value_type ?? "")}.
              {' '}ده هيأثر على كل طلب جديد من دلوقتي.
            </p>
            <div style={{ display: 'flex', gap: 8, justifyContent: 'flex-end', marginTop: 16 }}>
              <button onClick={() => setConfirmKey(null)} style={{ padding: '8px 14px', borderRadius: 8, border: '1px solid #D9D3C8', background: '#fff', cursor: 'pointer' }}>إلغاء</button>
              <button onClick={() => void doSave()} disabled={busy} style={{ padding: '8px 14px', borderRadius: 8, border: 'none', background: '#7A3B1E', color: '#fff', cursor: 'pointer' }}>تأكيد</button>
            </div>
          </div>
        </div>
      ) : null}
    </div>
  );
}
