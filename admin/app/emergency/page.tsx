'use client';

import { useEffect, useMemo, useRef, useState } from 'react';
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
  Toggle,
  btnCls,
  cx,
  ghostCls,
  inputCls,
} from '@/components/kit';
import { useToast } from '@/components/toast';
import { dateTime, errorText } from '@/lib/format';
import { requireClient } from '@/lib/settings';
import { NOT_WRITTEN, wrote } from '@/lib/write';
import { useAsync, usePolling } from '@/lib/use-async';

type AlertStatus = 'open' | 'acknowledged' | 'resolved' | 'false_alarm';

type Alert = {
  id: string;
  user_id: string;
  request_id: string | null;
  trip_id: string | null;
  kind: string;
  status: AlertStatus;
  lat: number | null;
  lng: number | null;
  note: string | null;
  contacts_notified: boolean;
  acknowledged_by: string | null;
  acknowledged_at: string | null;
  resolved_at: string | null;
  created_at: string;
  userName: string;
  userPhone: string;
  captainName: string;
  captainPhone: string;
};

const STATUS_LABEL: Record<AlertStatus, string> = {
  open: 'مفتوح',
  acknowledged: 'تم الاستلام',
  resolved: 'محلول',
  false_alarm: 'إنذار كاذب',
};

const STATUS_TONE: Record<AlertStatus, 'danger' | 'warn' | 'ok' | 'info'> = {
  open: 'danger',
  acknowledged: 'warn',
  resolved: 'ok',
  false_alarm: 'info',
};

const RESOLVED = new Set<AlertStatus>(['resolved', 'false_alarm']);

const loadAlerts = async (): Promise<Alert[]> => {
  const sb = requireClient();
  const { data, error } = await sb
    .from('emergency_alerts')
    .select('id, user_id, request_id, trip_id, kind, status, lat, lng, note, contacts_notified, acknowledged_by, acknowledged_at, resolved_at, created_at')
    .order('created_at', { ascending: false })
    .limit(200);
  if (error) throw new Error(`تعذّر تحميل بلاغات الطوارئ: ${error.message}`);

  const alerts = (data ?? []) as Omit<Alert, 'userName' | 'userPhone' | 'captainName' | 'captainPhone'>[];
  const userIds = new Set(alerts.map((alert) => alert.user_id).filter(Boolean));
  const tripIds = alerts.map((alert) => alert.trip_id).filter(Boolean) as string[];

  const captainByTrip = new Map<string, string>();
  if (tripIds.length > 0) {
    const { data: trips } = await sb.from('trips').select('id, captain_id').in('id', tripIds);
    for (const trip of (trips ?? []) as { id: string; captain_id: string | null }[]) {
      if (trip.captain_id) {
        captainByTrip.set(trip.id, trip.captain_id);
        userIds.add(trip.captain_id);
      }
    }
  }

  const names = new Map<string, { name: string; phone: string }>();
  if (userIds.size > 0) {
    const { data: users } = await sb.from('users').select('id, name, phone').in('id', [...userIds]);
    for (const user of (users ?? []) as { id: string; name: string | null; phone: string | null }[]) {
      names.set(user.id, { name: user.name ?? '—', phone: user.phone ?? '' });
    }
  }

  return alerts.map((alert) => {
    const captainId = alert.trip_id ? captainByTrip.get(alert.trip_id) : undefined;
    const captain = captainId ? names.get(captainId) : undefined;
    const user = names.get(alert.user_id);
    return {
      ...alert,
      userName: user?.name ?? '—',
      userPhone: user?.phone ?? '',
      captainName: captain?.name ?? '',
      captainPhone: captain?.phone ?? '',
    };
  });
};

export default function EmergencyPage() {
  const toast = useToast();
  const [tab, setTab] = useState<'unresolved' | 'resolved' | 'all'>('unresolved');
  const [detail, setDetail] = useState<Alert | null>(null);
  const [noteDraft, setNoteDraft] = useState('');
  const [soundOn, setSoundOn] = useState(true);
  const [flash, setFlash] = useState<string[]>([]);
  const known = useRef<Set<string> | null>(null);

  const { data, loading, error, reload } = useAsync(loadAlerts, []);

  usePolling(reload, 10000);

  useEffect(() => {
    const sb = requireClient();
    const channel = sb
      .channel('sos-live')
      .on('postgres_changes', { event: '*', schema: 'public', table: 'emergency_alerts' }, () => reload())
      .subscribe();
    return () => {
      void sb.removeChannel(channel);
    };
  }, [reload]);

  const alerts = useMemo(() => data ?? [], [data]);

  const playBeep = () => {
    try {
      const Ctor = window.AudioContext ?? (window as unknown as { webkitAudioContext?: typeof AudioContext }).webkitAudioContext;
      if (!Ctor) return;
      const context = new Ctor();
      const oscillator = context.createOscillator();
      const gain = context.createGain();
      oscillator.type = 'sine';
      oscillator.frequency.value = 880;
      gain.gain.value = 0.12;
      oscillator.connect(gain);
      gain.connect(context.destination);
      oscillator.start();
      oscillator.stop(context.currentTime + 0.45);
      oscillator.onended = () => void context.close();
    } catch {
      // Browsers require a user gesture before audio; a blocked beep is not an error.
    }
  };

  useEffect(() => {
    if (alerts.length === 0) return;
    if (known.current === null) {
      known.current = new Set(alerts.map((alert) => alert.id));
      return;
    }
    const incoming = alerts.filter((alert) => !known.current?.has(alert.id) && alert.status === 'open');
    for (const alert of alerts) known.current.add(alert.id);
    if (incoming.length > 0) {
      setFlash(incoming.map((alert) => alert.id));
      if (soundOn) playBeep();
      toast.error(`بلاغ طوارئ جديد: ${incoming[0].userName}`);
      const timer = window.setTimeout(() => setFlash([]), 4000);
      return () => window.clearTimeout(timer);
    }
    return undefined;
  }, [alerts, soundOn, toast]);

  const visible = useMemo(() => {
    if (tab === 'all') return alerts;
    return alerts.filter((alert) => (tab === 'resolved' ? RESOLVED.has(alert.status) : !RESOLVED.has(alert.status)));
  }, [alerts, tab]);

  const counts = useMemo(
    () => ({
      unresolved: alerts.filter((alert) => !RESOLVED.has(alert.status)).length,
      resolved: alerts.filter((alert) => RESOLVED.has(alert.status)).length,
    }),
    [alerts],
  );

  const update = async (alert: Alert, patch: Record<string, unknown>, message: string) => {
    const sb = requireClient();
    try {
      const { data: written, error: updateError } = await sb
        .from('emergency_alerts')
        .update(patch)
        .eq('id', alert.id)
        .select('id');
      if (updateError) throw new Error(updateError.message);
      if (!wrote(written)) throw new Error(NOT_WRITTEN);
      toast.success(message);
      setDetail(null);
      reload();
    } catch (err) {
      toast.error(errorText(err));
    }
  };

  const acknowledge = async (alert: Alert) => {
    const sb = requireClient();
    const { data: auth } = await sb.auth.getUser();
    await update(
      alert,
      { status: 'acknowledged', acknowledged_by: auth.user?.id ?? null, acknowledged_at: new Date().toISOString() },
      'تم استلام البلاغ',
    );
  };

  const resolve = async (alert: Alert, falseAlarm = false) =>
    update(
      alert,
      {
        status: falseAlarm ? 'false_alarm' : 'resolved',
        resolved_at: new Date().toISOString(),
      },
      falseAlarm ? 'سُجّل كإنذار كاذب' : 'تم إغلاق البلاغ',
    );

  const addNote = async (alert: Alert) => {
    if (!noteDraft.trim()) return;
    const stamp = dateTime(new Date().toISOString());
    const next = `${alert.note ? `${alert.note}\n` : ''}[${stamp}] ${noteDraft.trim()}`;
    await update(alert, { note: next }, 'أُضيفت ملاحظة الإدارة');
    setNoteDraft('');
  };

  return (
    <>
      <PageHeader
        title="طوارئ SOS"
        subtitle="بلاغات الأمان الواردة من التطبيق. الصفحة تتحدّث كل ١٠ ثوانٍ وبالبث المباشر، مع تنبيه صوتي عند وصول بلاغ جديد."
        actions={
          <>
            <button type="button" className={ghostCls} onClick={reload}>
              تحديث الآن
            </button>
          </>
        }
      />

      {error ? <div className="mb-4"><ErrorState message={error} onRetry={reload} /></div> : null}

      <div className="mb-4 grid gap-3 sm:grid-cols-3">
        <div className="rounded-lg border border-danger/40 bg-danger/10 p-4">
          <div className="text-xs text-[var(--danger)]">بلاغات مفتوحة</div>
          <div className="text-2xl font-bold text-ink">{counts.unresolved}</div>
        </div>
        <div className="rounded-lg border border-ok/40 bg-ok/10 p-4">
          <div className="text-xs text-[var(--accent)]">مغلقة</div>
          <div className="text-2xl font-bold text-ink">{counts.resolved}</div>
        </div>
        <Panel>
          <Toggle
            checked={soundOn}
            onChange={setSoundOn}
            label="تنبيه صوتي"
            hint="نغمة قصيرة عند وصول بلاغ جديد."
          />
        </Panel>
      </div>

      <Panel title="البلاغات" description={`${visible.length} بلاغ معروض`}>
        <Tabs
          active={tab}
          onChange={(next) => setTab(next as 'unresolved' | 'resolved' | 'all')}
          items={[
            { id: 'unresolved', label: 'غير محلولة', count: counts.unresolved },
            { id: 'resolved', label: 'محلولة', count: counts.resolved },
            { id: 'all', label: 'الكل', count: alerts.length },
          ]}
        />

        {loading ? (
          <SkeletonTable rows={4} cols={5} />
        ) : visible.length === 0 ? (
          <EmptyState
            icon="🛡"
            title="لا بلاغات"
            message="لا توجد بلاغات طوارئ في هذا التصنيف — وهذا هو الوضع الطبيعي."
          />
        ) : (
          <div className="flex flex-col gap-2">
            {visible.map((alert) => (
              <article
                key={alert.id}
                className={cx(
                  'rounded-md border p-3',
                  alert.status === 'open' ? 'border-danger/50 bg-danger/10' : 'border-line bg-surface2/60',
                  flash.includes(alert.id) && 'row-new',
                )}
              >
                <div className="flex flex-wrap items-start justify-between gap-2">
                  <div>
                    <div className="flex flex-wrap items-center gap-2">
                      <Badge tone={STATUS_TONE[alert.status]}>{STATUS_LABEL[alert.status]}</Badge>
                      <span className="font-semibold text-ink">{alert.userName}</span>
                      <span className="text-2xs text-muted" dir="ltr">
                        {alert.userPhone}
                      </span>
                      <span className="text-2xs text-muted">{alert.kind}</span>
                    </div>
                    <div className="mt-1 text-2xs text-muted">
                      {dateTime(alert.created_at)} · {alert.lat != null && alert.lng != null ? `${alert.lat}, ${alert.lng}` : 'بلا موقع'}
                      {alert.captainName ? ` · الكابتن: ${alert.captainName}` : ''}
                      {alert.contacts_notified ? ' · أُبلِغت جهات الاتصال' : ''}
                    </div>
                    {alert.note ? (
                      <p className="m-0 mt-1 whitespace-pre-line text-2xs text-muted">{alert.note}</p>
                    ) : null}
                  </div>
                  <div className="flex flex-wrap gap-1.5">
                    {alert.status === 'open' ? (
                      <button type="button" className={btnCls} onClick={() => void acknowledge(alert)}>
                        استلام
                      </button>
                    ) : null}
                    {!RESOLVED.has(alert.status) ? (
                      <button type="button" className={ghostCls} onClick={() => void resolve(alert)}>
                        حلّ
                      </button>
                    ) : null}
                    {alert.userPhone ? (
                      <a className={ghostCls} href={`tel:${alert.userPhone}`}>
                        اتصال بالمستخدم
                      </a>
                    ) : null}
                    {alert.captainPhone ? (
                      <a className={ghostCls} href={`tel:${alert.captainPhone}`}>
                        اتصال بالكابتن
                      </a>
                    ) : null}
                    <button
                      type="button"
                      className={ghostCls}
                      onClick={() => {
                        setDetail(alert);
                        setNoteDraft('');
                      }}
                    >
                      ملاحظات
                    </button>
                  </div>
                </div>
              </article>
            ))}
          </div>
        )}
      </Panel>

      <Modal open={detail != null} title="تفاصيل البلاغ" onClose={() => setDetail(null)}>
        {detail ? (
          <div className="flex flex-col gap-3 text-sm">
            <div className="grid grid-cols-2 gap-2">
              <div>
                <div className="text-2xs text-muted">المستخدم</div>
                <div className="text-ink">{detail.userName}</div>
              </div>
              <div>
                <div className="text-2xs text-muted">الهاتف</div>
                <div className="text-ink" dir="ltr">
                  {detail.userPhone || '—'}
                </div>
              </div>
              <div>
                <div className="text-2xs text-muted">الكابتن</div>
                <div className="text-ink">{detail.captainName || '—'}</div>
              </div>
              <div>
                <div className="text-2xs text-muted">الحالة</div>
                <div className="text-ink">{STATUS_LABEL[detail.status]}</div>
              </div>
              <div>
                <div className="text-2xs text-muted">الوقت</div>
                <div className="text-ink">{dateTime(detail.created_at)}</div>
              </div>
              <div>
                <div className="text-2xs text-muted">الموقع</div>
                <div className="text-ink">
                  {detail.lat != null && detail.lng != null ? (
                    <a
                      className="text-brand hover:underline"
                      href={`https://maps.google.com/?q=${detail.lat},${detail.lng}`}
                      target="_blank"
                      rel="noreferrer"
                    >
                      {detail.lat}, {detail.lng} ↗
                    </a>
                  ) : (
                    'غير متاح'
                  )}
                </div>
              </div>
            </div>

            {detail.note ? (
              <div className="rounded-md border border-line bg-surface2/60 p-3">
                <div className="mb-1 text-2xs text-muted">سجل الملاحظات</div>
                <p className="m-0 whitespace-pre-line text-xs text-ink">{detail.note}</p>
              </div>
            ) : null}

            <Field label="إضافة ملاحظة إدارية">
              <textarea
                className={cx(inputCls, 'h-20')}
                value={noteDraft}
                onChange={(event) => setNoteDraft(event.target.value)}
                placeholder="ما الذي جرى؟ من تواصلت معه؟"
              />
            </Field>
            <div className="flex flex-wrap gap-2">
              <button type="button" className={btnCls} onClick={() => void addNote(detail)}>
                حفظ الملاحظة
              </button>
              {!RESOLVED.has(detail.status) ? (
                <>
                  <button type="button" className={ghostCls} onClick={() => void resolve(detail)}>
                    حلّ البلاغ
                  </button>
                  <button type="button" className={ghostCls} onClick={() => void resolve(detail, true)}>
                    إنذار كاذب
                  </button>
                </>
              ) : null}
            </div>
          </div>
        ) : null}
      </Modal>
    </>
  );
}
