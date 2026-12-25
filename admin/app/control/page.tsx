'use client';

import Link from 'next/link';
import { useCallback, useEffect, useMemo, useState } from 'react';
import { dateTime } from '@/lib/format';
import { getSupabase } from '@/lib/supabase';
import { writeSetting } from '@/lib/settings';
import { FEATURE_FLAGS, type FlagMeta } from '@/lib/constants';
import { useServiceNames } from '@/lib/order-kinds';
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

const SERVICE_ICONS: Record<string, string> = {
  scooter: '🛵',
  ride: '🛵',
  ship: '📦',
  delivery_agent: '🛵',
  grocery: '🛒',
  school: '🎒',
};
const serviceIcon = (code: string) => SERVICE_ICONS[code] ?? '•';

export default function ControlPage() {
  const serviceNames = useServiceNames();
  const [serviceTab, setServiceTab] = useState('shared');
  const [tab, setTab] = useState('flags');
  const [loading, setLoading] = useState(true);
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState<{ tone: 'ok' | 'error' | 'warn'; text: string } | null>(null);

  const [flags, setFlags] = useState<Record<string, boolean>>(() =>
    Object.fromEntries(FEATURE_FLAGS.map((flag) => [flag.key, flag.defaultOn])),
  );
  const [services, setServices] = useState<ServiceRow[]>([]);
  const [systemState, setSystemState] = useState<'online' | 'maintenance'>('online');
  // The two proof switches. The admin's master outranks the rider's own choice:
  // off here means nobody is asked, whatever the rider picked.
  const [proofPhoto, setProofPhoto] = useState(true);
  const [proofCode, setProofCode] = useState(true);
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
        .in('key', [
          'system_state',
          'general',
          'delivery_photo_required',
          'delivery_code_required',
          ...FEATURE_FLAGS.map((flag) => flag.key),
        ]),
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
    setProofPhoto(byKey.get('delivery_photo_required') !== false);
    setProofCode(byKey.get('delivery_code_required') !== false);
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

  const saveProof = async () => {
    setBusy(true);
    try {
      await writeSetting('delivery_photo_required', proofPhoto);
      await writeSetting('delivery_code_required', proofCode);
      setMessage({
        tone: 'ok',
        text: proofPhoto && proofCode
          ? 'تم الحفظ: الصورة والكود مطلوبين زي ما هما، إلا لو المستخدم قافل حاجة منهم في إعدادات الأمان.'
          : 'تم الحفظ: اللي قافلته هنا مش هيتطلب من أي حد، حتى لو المستخدم مختار إنه مطلوب.',
      });
    } catch (err) {
      setMessage({ tone: 'error', text: err instanceof Error ? err.message : 'تعذّر حفظ إثبات التسليم.' });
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
          <h1 style={{ margin: 0, fontSize: 'var(--fs-xl)' }}>مركز التحكم</h1>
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
          // «مشتركة» first: it holds the switches that affect everything — the
          // proof steps, the feature flags and the platform state. Opening on
          // the orders tab put a link to another screen where the control
          // centre's own controls should be.
          { id: 'shared', label: 'مشتركة' },
          { id: 'ride', label: serviceNames.ride ?? 'الركاب' },
        ]}
        active={serviceTab}
        onChange={setServiceTab}
      />

      {serviceTab === 'ride' ? (
        <>
          <Panel title="إظهار الخدمات والمركبات" description="تُدار من صفحة الخدمة فقط، حتى يكون القرار من مكان واحد.">
            <p style={{ fontSize: 'var(--fs-xs)', color: 'var(--muted)', margin: 0 }}>
              الإظهار والإخفاء بيتمّوا من صفحة الخدمات: خدمة، نطاق، أو مركبة. مركز التحكم مش بيكرّر القرار ده.
            </p>
            <div style={{ marginTop: 10 }}>
              <a href="/services" className="small">فتح صفحة الخدمات ←</a>
            </div>
          </Panel>
        </>
      ) : null}

      {serviceTab === 'shared' ? (
        <>
          <div className="split-2">
        <Panel
          title="المرحلة الحالية"
          description="الخدمات تُدار من صفحة الخدمات، ومفتاح كل خدمة في صفها هناك."
        >
          <div className="flex flex-col gap-2">
            <p className="m-0 text-sm text-ink">
              {services.filter((service) => service.active).length === services.length
                ? 'كل الخدمات ظاهرة في التطبيق.'
                : `${services.filter((service) => service.active).length} من ${services.length} خدمة ظاهرة في التطبيق.`}
            </p>
            <p className="m-0 text-2xs text-muted">
              المرحلة هنا للقراءة فقط: الإظهار والإخفاء في مكان واحد، صفحة الخدمات، عشان مفيش مفتاحين
              لنفس الخدمة.
            </p>
            <Link href="/services" className="btn btn-ghost">
              الخدمات
            </Link>
          </div>
        </Panel>

        <Panel title="معاينة حيّة" description="ما يراه الراكب في الشاشة الرئيسية الآن.">
          <div className="preview-phone">
            <div className="preview-title">الخدمات في تطبيق الراكب</div>
            <div className="preview-grid">
              {services.length === 0 ? (
                <span style={{ fontSize: 'var(--fs-xs)', color: 'var(--muted)' }}>لا توجد خدمات.</span>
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
            <div style={{ marginTop: 10, fontSize: 'var(--fs-2xs)', color: 'var(--muted)' }}>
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
                  <div style={{ fontSize: 'var(--fs-xs)', fontWeight: 700, color: 'var(--muted)', marginBottom: 6 }}>{group}</div>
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
                <span style={{ fontSize: 'var(--fs-2xs)', color: 'var(--muted)' }}>
                  كل مفتاح يُحفظ في <code>app_settings</code> باسمه، ويقرأه التطبيق عند بدء التشغيل.
                </span>
              </div>
            </>
          ) : null}

          {tab === 'general' ? (
            <>
              <div className="switch-group">
                <div className="switch-group-title">إثبات التسليم</div>
                <div className="split-2">
                  <Toggle
                    label="صورة التسليم"
                    hint="لما تتقفل، مفيش مندوب بيتطلب منه صورة عند التسليم — حتى لو المستخدم مختار إنها مطلوبة."
                    checked={proofPhoto}
                    onChange={setProofPhoto}
                    testId="proof-photo"
                    stateWords={['مطلوبة', 'مش مطلوبة']}
                  />
                  <Toggle
                    label="كود التسليم"
                    hint="لما تتقفل، مفيش كود بيتطلب من العميل عند التسليم — حتى لو المستخدم مختار إنه مطلوب."
                    checked={proofCode}
                    onChange={setProofCode}
                    testId="proof-code"
                    stateWords={['مطلوب', 'مش مطلوب']}
                  />
                </div>
                <div className="row switch-group-save">
                  <button type="button" onClick={() => void saveProof()} disabled={busy || loading}>
                    {busy ? 'جارٍ الحفظ…' : 'حفظ إثبات التسليم'}
                  </button>
                </div>
              </div>

              <div className="split-2">
                <label className="field" style={{ margin: 0 }}>
                  <span style={{ fontSize: 'var(--fs-xs)', color: 'var(--muted)' }}>حالة التطبيق</span>
                  <select
                    value={systemState}
                    disabled
                    onChange={(e) => setSystemState(e.target.value === 'maintenance' ? 'maintenance' : 'online')}
                  >
                    <option value="online">نشط</option>
                    <option value="maintenance">صيانة</option>
                  </select>
                  {/* The row is written and read back, and nothing in the app
                      reads it: the switch does not close the app. It is disabled
                      rather than annotated — a control that saves and changes
                      nothing is the trap, and a note under a working-looking
                      select is read after the damage. It comes back the day the
                      app reads the row on launch. */}
                  <span className="control-note-danger">
                    مقفول: التطبيق مش بيقرا الحالة دي، فاختيار «صيانة» مش بيوقف التطبيق. القيمة المحفوظة ظاهرة هنا للعلم بس.
                  </span>
                </label>
                <label className="field" style={{ margin: 0 }}>
                  <span style={{ fontSize: 'var(--fs-xs)', color: 'var(--muted)' }}>العملة الافتراضية</span>
                  <input
                    value={general.currency}
                    dir="ltr"
                    onChange={(e) => setGeneral((current) => ({ ...current, currency: e.target.value.toUpperCase() }))}
                  />
                </label>
                <label className="field" style={{ margin: 0 }}>
                  <span style={{ fontSize: 'var(--fs-xs)', color: 'var(--muted)' }}>اللغة الافتراضية</span>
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
                  <span style={{ fontSize: 'var(--fs-xs)', color: 'var(--muted)' }}>الحد الأدنى لقيمة الطلب</span>
                  <input
                    type="number"
                    min={0}
                    value={general.min_order}
                    onChange={(e) => setGeneral((current) => ({ ...current, min_order: Number(e.target.value) || 0 }))}
                  />
                </label>
              </div>
              <label className="field" style={{ marginTop: 10 }}>
                <span style={{ fontSize: 'var(--fs-xs)', color: 'var(--muted)' }}>رسالة وضع الصيانة</span>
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
                      <td>{dateTime(row.created_at)}</td>
                      <td style={{ fontFamily: 'monospace', fontSize: 'var(--fs-2xs)', direction: 'ltr' }}>{row.action}</td>
                      <td style={{ fontFamily: 'monospace', fontSize: 'var(--fs-2xs)', direction: 'ltr' }}>{row.entity_type}</td>
                      <td style={{ direction: 'ltr', fontSize: 'var(--fs-2xs)' }}>{row.user_id ? row.user_id.slice(0, 8) : 'system'}</td>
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
