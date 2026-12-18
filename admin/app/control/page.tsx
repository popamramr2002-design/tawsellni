'use client';

import { useCallback, useEffect, useMemo, useState } from 'react';
import { getSupabase } from '@/lib/supabase';
import { writeSetting } from '@/lib/settings';
import { FEATURE_FLAGS, type FlagMeta } from '@/lib/constants';
import { Badge, EmptyState, Panel, Tabs, Toggle, cx } from '@/components/kit';
import { Icon } from '@/components/icons';
import { Notice } from '@/components/ui';

type ServiceRow = { id: string; code: string; name_ar: string; icon: string; sort_order: number; active: boolean };
type AuditRow = {
  id: string;
  action: string;
  entity_type: string;
  entity_id: string | null;
  created_at: string;
  user_id: string | null;
};
type General = {
  currency: string;
  language: 'ar' | 'en';
  min_order: number;
  maintenance_message: string;
};

const GENERAL_DEFAULTS: General = {
  currency: 'EGP',
  language: 'ar',
  min_order: 0,
  maintenance_message: 'التطبيق في الصيانة، نعود قريبًا.',
};

const PHASES = [
  {
    id: 'mvp',
    title: 'المرحلة الأولى — إطلاق محدود',
    hint: 'توصيل الركاب فقط مفعّل، والمركبة الوحيدة الموتوسيكل. باقي الخدمات والمركبات جاهزة ومخفية.',
    icon: 'scooter' as const,
  },
  {
    id: 'expansion',
    title: 'المرحلة الثانية — التوسّع',
    hint: 'كل الخدمات والمركبات مفعّلة. تُفتح تدريجيًا من هنا بدون تحديث التطبيق.',
    icon: 'flag' as const,
  },
];

const RIDE_VEHICLE_KEYS = ['ride:scooter', 'ride:private', 'ride:tricycle', 'ride:van', 'ride:bus'];

const SERVICE_ICONS: Record<string, string> = {
  scooter: '🛵',
  ride: '🛵',
  ship: '📦',
  delivery_agent: '🛵',
  grocery: '🛒',
  school: '🎒',
};
const RIDE_SERVICE_CODES = ['scooter', 'ride'];

const serviceIcon = (code: string) => SERVICE_ICONS[code] ?? '•';

const SCOOTER_FLAGS = [
  'ride_booking_enabled',
  'ride_tracking_enabled',
  'ride_chat_enabled',
  'ride_rating_enabled',
  'captain_vehicle_enabled',
  'captain_trip_enabled',
  'captain_pin_enabled',
  'realtime_enabled',
];

export default function ControlPage() {
  const [serviceTab, setServiceTab] = useState('ride');
  const [tab, setTab] = useState('flags');
  const [loading, setLoading] = useState(true);
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState<{ tone: 'ok' | 'error' | 'warn'; text: string } | null>(null);

  const [flags, setFlags] = useState<Record<string, boolean>>(() =>
    Object.fromEntries(FEATURE_FLAGS.map((flag) => [flag.key, flag.defaultOn])),
  );
  const [services, setServices] = useState<ServiceRow[]>([]);
  const [systemState, setSystemState] = useState<'online' | 'maintenance'>('online');
  const [phase, setPhase] = useState<'mvp' | 'expansion'>('mvp');
  const [general, setGeneral] = useState<General>(GENERAL_DEFAULTS);
  const [audit, setAudit] = useState<AuditRow[]>([]);
  const [auditError, setAuditError] = useState<string | null>(null);

  const load = useCallback(async () => {
    const sb = getSupabase();
    if (!sb) {
      setLoading(false);
      return;
    }
    setLoading(true);
    const [settings, serviceRows, logRows] = await Promise.all([
      sb
        .from('app_settings')
        .select('key, value')
        .in('key', ['system_state', 'launch_phase', 'general', ...FEATURE_FLAGS.map((flag) => flag.key)]),
      sb.from('services').select('id, code, name_ar, icon, sort_order, active').order('sort_order'),
      sb
        .from('audit_logs')
        .select('id, action, entity_type, entity_id, created_at, user_id')
        .order('created_at', { ascending: false })
        .limit(20),
    ]);

    const rows = (settings.data ?? []) as { key: string; value: unknown }[];
    const byKey = new Map(rows.map((row) => [row.key, row.value]));
    const nextFlags: Record<string, boolean> = {};
    for (const flag of FEATURE_FLAGS) {
      const stored = byKey.get(flag.key);
      nextFlags[flag.key] = typeof stored === 'boolean' ? stored : flag.defaultOn;
    }
    setFlags(nextFlags);
    setSystemState(byKey.get('system_state') === 'maintenance' ? 'maintenance' : 'online');
    setPhase(byKey.get('launch_phase') === 'expansion' ? 'expansion' : 'mvp');
    const savedGeneral = (byKey.get('general') ?? {}) as Partial<General>;
    setGeneral({ ...GENERAL_DEFAULTS, ...savedGeneral });
    setServices((serviceRows.data ?? []) as ServiceRow[]);

    if (logRows.error) {
      setAuditError(
        'سجل التعديلات غير متاح — طبّق 0061_admin_control_center.sql لتفعيل جدول audit_logs والمشغّل الذي يكتب فيه.',
      );
      setAudit([]);
    } else {
      setAuditError(null);
      setAudit((logRows.data ?? []) as AuditRow[]);
    }
    setLoading(false);
  }, []);

  useEffect(() => {
    void load();
  }, [load]);

  const activeServices = useMemo(() => services.filter((service) => service.active), [services]);

  const saveFlags = async () => {
    setBusy(true);
    try {
      for (const flag of FEATURE_FLAGS) {
        await writeSetting(flag.key, flags[flag.key] ?? false);
      }
      setMessage({ tone: 'ok', text: 'تم حفظ المزايا. التطبيق يقرأها عند التشغيل التالي أو عند التحديث.' });
    } catch (err) {
      setMessage({ tone: 'error', text: err instanceof Error ? err.message : 'تعذّر حفظ المزايا.' });
    } finally {
      setBusy(false);
    }
  };

  const applyPhase = async (next: 'mvp' | 'expansion') => {
    const sb = getSupabase();
    if (!sb) return;
    setBusy(true);
    try {
      if (next === 'mvp') {
        // Scooter stays on; every other service keeps its row and its data.
        const { error } = await sb
          .from('services')
          .update({ active: false })
          .not('code', 'in', `(${RIDE_SERVICE_CODES.join(',')})`);
        if (error) throw new Error(`تعذّر تحديث الخدمات: ${error.message}`);
        const { error: rideError } = await sb
          .from('services')
          .update({ active: true })
          .in('code', RIDE_SERVICE_CODES);
        if (rideError) throw new Error(`تعذّر تفعيل خدمة المشوار: ${rideError.message}`);
      } else {
        const codes = services.map((service) => service.code);
        const { error } = await sb.from('services').update({ active: true }).in('code', codes);
        if (error) throw new Error(`تعذّر تفعيل الخدمات: ${error.message}`);
      }
      // Vehicles of the `/ride` screen: phase 1 keeps the motorbike only.
      const { data: optionsRow } = await sb
        .from('app_settings')
        .select('value')
        .eq('key', 'vehicle_options')
        .maybeSingle();
      const currentOptions = (optionsRow?.value ?? {}) as Record<
        string,
        { visible?: boolean; hourly_rate?: number }
      >;
      const nextOptions: Record<string, { visible: boolean; hourly_rate: number }> = {};
      for (const [key, value] of Object.entries(currentOptions)) {
        if (value && typeof value === 'object') {
          nextOptions[key] = { visible: value.visible !== false, hourly_rate: Number(value.hourly_rate ?? 0) };
        }
      }
      for (const key of RIDE_VEHICLE_KEYS) {
        nextOptions[key] = {
          visible: next === 'expansion' ? true : key === 'ride:scooter',
          hourly_rate: Number(nextOptions[key]?.hourly_rate ?? 0),
        };
      }
      await writeSetting('vehicle_options', nextOptions);
      await writeSetting('launch_phase', next);

      const nextFlags = { ...flags };
      if (next === 'mvp') {
        for (const key of SCOOTER_FLAGS) nextFlags[key] = true;
        nextFlags.grocery_enabled = false;
        nextFlags.school_parent_enabled = false;
        nextFlags.school_tracking_enabled = false;
        nextFlags.school_captain_enabled = false;
        nextFlags.ship_booking_enabled = false;
        nextFlags.ship_tracking_enabled = false;
        nextFlags.use_new_shells = false;
      }
      for (const key of Object.keys(nextFlags)) {
        await writeSetting(key, nextFlags[key]);
      }
      setFlags(nextFlags);
      setPhase(next);
      setMessage({
        tone: 'ok',
        text:
          next === 'mvp'
            ? 'تم تطبيق المرحلة الأولى: توصيل الركاب والموتوسيكل فقط مفعّلان، والباقي جاهز ومخفي.'
            : 'تم تطبيق مرحلة التوسّع: كل الخدمات والمركبات مفعّلة.',
      });
      await load();
    } catch (err) {
      setMessage({ tone: 'error', text: err instanceof Error ? err.message : 'تعذّر تطبيق المرحلة.' });
    } finally {
      setBusy(false);
    }
  };

  const toggleService = async (row: ServiceRow) => {
    const sb = getSupabase();
    if (!sb) return;
    const next = !row.active;
    setServices((current) => current.map((item) => (item.id === row.id ? { ...item, active: next } : item)));
    const { error } = await sb
      .from('services')
      .update({ active: next, updated_at: new Date().toISOString() })
      .eq('id', row.id);
    if (error) {
      setServices((current) => current.map((item) => (item.id === row.id ? { ...item, active: row.active } : item)));
      setMessage({ tone: 'error', text: `تعذّر تحديث «${row.name_ar}»: ${error.message}` });
      return;
    }
    setMessage({
      tone: 'ok',
      text: next ? `تم تفعيل «${row.name_ar}» — يظهر في شاشة الراكب.` : `تم تعطيل «${row.name_ar}» — يظهر كـ«قريبًا».`,
    });
  };

  const saveGeneral = async () => {
    setBusy(true);
    try {
      await writeSetting('system_state', systemState);
      await writeSetting('general', general);
      setMessage({ tone: 'ok', text: 'تم حفظ الحالة العامة. يسري على التطبيق فورًا عند التحديث.' });
    } catch (err) {
      setMessage({ tone: 'error', text: err instanceof Error ? err.message : 'تعذّر حفظ الحالة العامة.' });
    } finally {
      setBusy(false);
    }
  };

  const groups = useMemo(() => {
    const map = new Map<string, FlagMeta[]>();
    for (const flag of FEATURE_FLAGS) {
      const list = map.get(flag.group) ?? [];
      list.push(flag);
      map.set(flag.group, list);
    }
    return [...map.entries()];
  }, []);

  return (
    <>
      <div className="section-head">
        <div>
          <h1 style={{ margin: 0, fontSize: 22 }}>مركز التحكم</h1>
          <p>الإطلاق التدريجي والمزايا وحالة النظام — كل تعديل يُحفظ في app_settings ويُقرأ من التطبيق.</p>
        </div>
        <div className="row">
          <button type="button" className="ghost" onClick={() => void load()} disabled={busy || loading}>
            <Icon name="chart" size={15} /> تحديث البيانات
          </button>
        </div>
      </div>

      {message ? <Notice tone={message.tone}>{message.text}</Notice> : null}

      <Tabs
        items={[
          { id: 'ride', label: 'توصيل الركاب' },
          { id: 'shared', label: 'مشتركة' },
        ]}
        active={serviceTab}
        onChange={setServiceTab}
      />

      {serviceTab === 'ride' ? (
        <>
          <Panel title="خدمات توصيل الركاب" description="تفعيل أو تعطيل خدمة توصيل الركاب والخدمات المرتبطة بها.">
            <table>
              <thead>
                <tr>
                  <th>الخدمة</th>
                  <th>الكود</th>
                  <th>الترتيب</th>
                  <th>الحالة</th>
                  <th />
                </tr>
              </thead>
              <tbody>
                {services
                  .filter((service) => RIDE_SERVICE_CODES.includes(service.code))
                  .map((service) => (
                    <tr key={service.id}>
                      <td style={{ fontWeight: 600 }}>{service.name_ar}</td>
                      <td style={{ direction: 'ltr', fontFamily: 'monospace', fontSize: 11 }}>{service.code}</td>
                      <td>{service.sort_order}</td>
                      <td>{service.active ? <Badge tone="ok">مفعّلة</Badge> : <Badge tone="warn">معطّلة</Badge>}</td>
                      <td>
                        <button
                          type="button"
                          className={service.active ? 'ghost small' : 'small'}
                          disabled={busy}
                          onClick={() => void toggleService(service)}
                        >
                          {service.active ? 'تعطيل' : 'تفعيل'}
                        </button>
                      </td>
                    </tr>
                  ))}
              </tbody>
            </table>
            {services.filter((s) => RIDE_SERVICE_CODES.includes(s.code)).length === 0 ? (
              <p style={{ fontSize: 12, color: 'var(--muted)' }}>لا توجد خدمات توصيل ركاب في الجدول.</p>
            ) : null}
          </Panel>

          <Panel title="مزايا توصيل الركاب" description="الرايات التي تتحكم في شاشات حجز وتتبع الرحلة.">
            <div className="split-2">
              {FEATURE_FLAGS.filter((flag) => SCOOTER_FLAGS.includes(flag.key)).map((flag) => (
                <Toggle
                  key={flag.key}
                  label={flag.label}
                  hint={`${flag.description} (${flag.key})`}
                  checked={flags[flag.key] ?? flag.defaultOn}
                  onChange={(next) => setFlags((current) => ({ ...current, [flag.key]: next }))}
                  testId={`flag-${flag.key}`}
                />
              ))}
            </div>
            <div className="row" style={{ marginTop: 10 }}>
              <button type="button" onClick={() => void saveFlags()} disabled={busy || loading}>
                {busy ? 'جارٍ الحفظ…' : 'حفظ مزايا توصيل الركاب'}
              </button>
            </div>
          </Panel>
        </>
      ) : null}

      {serviceTab === 'shared' ? (
        <>
          <div className="split-2">
        <Panel title="مرحلة الإطلاق" description="تبديل المرحلة يفعّل أو يعطّل الخدمات فعليًا في قاعدة البيانات.">
          <div style={{ display: 'grid', gap: 8 }}>
            {PHASES.map((option) => (
              <button
                key={option.id}
                type="button"
                onClick={() => void applyPhase(option.id as 'mvp' | 'expansion')}
                disabled={busy || loading}
                className={cx('accordion-head')}
                style={{
                  border: `1px solid ${phase === option.id ? 'var(--primary)' : 'var(--border)'}`,
                  borderRadius: 12,
                  background: phase === option.id ? 'var(--primary-soft)' : 'transparent',
                  alignItems: 'flex-start',
                  textAlign: 'start',
                  gap: 10,
                }}
              >
                <Icon name={option.icon} size={18} />
                <span style={{ display: 'grid', gap: 2 }}>
                  <strong style={{ fontSize: 13.5 }}>{option.title}</strong>
                  <span style={{ fontSize: 11.5, color: 'var(--muted)', fontWeight: 500 }}>{option.hint}</span>
                </span>
                {phase === option.id ? <Badge tone="ok">الحالية</Badge> : null}
              </button>
            ))}
          </div>
        </Panel>

        <Panel title="معاينة حيّة" description="ما يراه الراكب في الشاشة الرئيسية الآن.">
          <div className="preview-phone">
            <div className="preview-title">الخدمات في تطبيق الراكب</div>
            <div className="preview-grid">
              {services.length === 0 ? (
                <span style={{ fontSize: 12, color: 'var(--muted)' }}>لا توجد خدمات.</span>
              ) : (
                services.map((service) => (
                  <div key={service.id} className={cx('preview-tile', !service.active && 'soon')}>
                    <span aria-hidden>{serviceIcon(service.code)}</span>
                    <span>{service.name_ar}</span>
                    {!service.active ? <span className="soon-tag">قريبًا</span> : null}
                  </div>
                ))
              )}
            </div>
            <div style={{ marginTop: 10, fontSize: 11, color: 'var(--muted)' }}>
              {activeServices.length} خدمة ظاهرة · {services.length - activeServices.length} معطّلة
            </div>
          </div>
        </Panel>
      </div>

      <div style={{ marginTop: 14 }}>
        <Panel
          title="التحكم الكامل"
          description="المزايا، الخدمات، الحالة العامة، وسجل التعديلات."
        >
          <Tabs
            items={[
              { id: 'flags', label: 'المزايا', count: FEATURE_FLAGS.length },
              { id: 'services', label: 'الخدمات', count: services.length },
              { id: 'general', label: 'الحالة العامة' },
              { id: 'audit', label: 'سجل التعديلات', count: audit.length },
            ]}
            active={tab}
            onChange={setTab}
          />

          {tab === 'flags' ? (
            <>
              {groups.map(([group, list]) => (
                <div key={group} style={{ marginBottom: 14 }}>
                  <div style={{ fontSize: 12, fontWeight: 700, color: 'var(--muted)', marginBottom: 6 }}>{group}</div>
                  <div className="split-2">
                    {list.map((flag) => (
                      <Toggle
                        key={flag.key}
                        label={flag.label}
                        hint={`${flag.description} (${flag.key})`}
                        checked={flags[flag.key] ?? flag.defaultOn}
                        onChange={(next) => setFlags((current) => ({ ...current, [flag.key]: next }))}
                        testId={`flag-${flag.key}`}
                      />
                    ))}
                  </div>
                </div>
              ))}
              <div className="row">
                <button type="button" onClick={() => void saveFlags()} disabled={busy || loading}>
                  {busy ? 'جارٍ الحفظ…' : 'حفظ المزايا'}
                </button>
                <span style={{ fontSize: 11.5, color: 'var(--muted)' }}>
                  كل مفتاح يُحفظ في <code>app_settings</code> باسمه، ويقرأه التطبيق عند بدء التشغيل.
                </span>
              </div>
            </>
          ) : null}

          {tab === 'services' ? (
            <table>
              <thead>
                <tr>
                  <th>الخدمة</th>
                  <th>الكود</th>
                  <th>الترتيب</th>
                  <th>الحالة</th>
                  <th />
                </tr>
              </thead>
              <tbody>
                {services.map((service) => (
                  <tr key={service.id}>
                    <td style={{ fontWeight: 600 }}>{service.name_ar}</td>
                    <td style={{ direction: 'ltr', fontFamily: 'monospace', fontSize: 11 }}>{service.code}</td>
                    <td>{service.sort_order}</td>
                    <td>{service.active ? <Badge tone="ok">مفعّلة</Badge> : <Badge tone="warn">معطّلة</Badge>}</td>
                    <td>
                      <button
                        type="button"
                        className={service.active ? 'ghost small' : 'small'}
                        disabled={busy}
                        onClick={() => void toggleService(service)}
                      >
                        {service.active ? 'تعطيل' : 'تفعيل'}
                      </button>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          ) : null}

          {tab === 'general' ? (
            <>
              <div className="split-2">
                <label className="field" style={{ margin: 0 }}>
                  <span style={{ fontSize: 12, color: 'var(--muted)' }}>حالة التطبيق</span>
                  <select
                    value={systemState}
                    onChange={(e) => setSystemState(e.target.value === 'maintenance' ? 'maintenance' : 'online')}
                  >
                    <option value="online">نشط</option>
                    <option value="maintenance">صيانة</option>
                  </select>
                </label>
                <label className="field" style={{ margin: 0 }}>
                  <span style={{ fontSize: 12, color: 'var(--muted)' }}>العملة الافتراضية</span>
                  <input
                    value={general.currency}
                    dir="ltr"
                    onChange={(e) => setGeneral((current) => ({ ...current, currency: e.target.value.toUpperCase() }))}
                  />
                </label>
                <label className="field" style={{ margin: 0 }}>
                  <span style={{ fontSize: 12, color: 'var(--muted)' }}>اللغة الافتراضية</span>
                  <select
                    value={general.language}
                    onChange={(e) =>
                      setGeneral((current) => ({ ...current, language: e.target.value === 'en' ? 'en' : 'ar' }))
                    }
                  >
                    <option value="ar">العربية</option>
                    <option value="en">English</option>
                  </select>
                </label>
                <label className="field" style={{ margin: 0 }}>
                  <span style={{ fontSize: 12, color: 'var(--muted)' }}>الحد الأدنى لقيمة الطلب</span>
                  <input
                    type="number"
                    min={0}
                    value={general.min_order}
                    onChange={(e) => setGeneral((current) => ({ ...current, min_order: Number(e.target.value) || 0 }))}
                  />
                </label>
              </div>
              <label className="field" style={{ marginTop: 10 }}>
                <span style={{ fontSize: 12, color: 'var(--muted)' }}>رسالة وضع الصيانة</span>
                <textarea
                  rows={2}
                  value={general.maintenance_message}
                  onChange={(e) => setGeneral((current) => ({ ...current, maintenance_message: e.target.value }))}
                />
              </label>
              <div className="row">
                <button type="button" onClick={() => void saveGeneral()} disabled={busy || loading}>
                  {busy ? 'جارٍ الحفظ…' : 'حفظ الحالة العامة'}
                </button>
              </div>
            </>
          ) : null}

          {tab === 'audit' ? (
            auditError ? (
              <Notice tone="warn">{auditError}</Notice>
            ) : audit.length === 0 ? (
              <EmptyState title="لا توجد تعديلات مسجّلة" message="سيظهر هنا كل تعديل على الإعدادات مع من عدّله ووقته." />
            ) : (
              <table>
                <thead>
                  <tr>
                    <th>الوقت</th>
                    <th>الإجراء</th>
                    <th>الجدول</th>
                    <th>المستخدم</th>
                  </tr>
                </thead>
                <tbody>
                  {audit.map((row) => (
                    <tr key={row.id}>
                      <td>{new Date(row.created_at).toLocaleString('ar-EG')}</td>
                      <td style={{ fontFamily: 'monospace', fontSize: 11, direction: 'ltr' }}>{row.action}</td>
                      <td style={{ fontFamily: 'monospace', fontSize: 11, direction: 'ltr' }}>{row.entity_type}</td>
                      <td style={{ direction: 'ltr', fontSize: 11 }}>{row.user_id ? row.user_id.slice(0, 8) : 'system'}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            )
          ) : null}
        </Panel>
      </div>
        </>
      ) : null}
    </>
  );
}
