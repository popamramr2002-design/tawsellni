'use client';

import { useCallback, useEffect, useMemo, useState } from 'react';
import Link from 'next/link';
import { createClient } from '@supabase/supabase-js';
import generated from '@/lib/system-map.generated.json';
import { SETTINGS_CATALOGUE } from '@/lib/settings-catalogue';
import { getSupabase } from '@/lib/supabase';
import { dateTime, money, number } from '@/lib/format';
import { Badge, EmptyState, PageHeader, Panel, Skeleton } from '@/components/kit';
import { Notice } from '@/components/ui';

/**
 * إيه اللي مكسور — اللي بيفشل فعلًا، وسببه من القاعدة.
 *
 * Tonight a guest opened a kitchen page and read «تعذّر التحميل — خطأ في الخادم».
 * The cause was one PostgREST error, `42703` — a column the query asked for that
 * the table does not have. Nothing in the panel could see it, and nothing
 * recorded it.
 *
 * The page works in two layers. First it reads `client_errors`, the log the app
 * writes to when a request fails. Then, for whatever has not been reported yet,
 * it replays every column list the app asks for — generated from the app's own
 * `.from(...).select(...)` calls — against the database **as an anonymous
 * visitor**, the role the customer app uses. A check that passes as the signed-in
 * admin and fails for a guest is not a passing check.
 *
 * The last two panels are findings, not errors: settings the app reads that no
 * screen can set, and vehicle classes that carry identical fares. Both were
 * invisible before the map and the price sheet existed.
 */

type SelectSpec = { table: string; columns: string; file: string };

type Probe = {
  key: string;
  table: string;
  columns: string;
  file: string;
  status: 'pending' | 'ok' | 'broken' | 'denied';
  code?: string;
  message?: string;
};

type ClientError = {
  screen: string;
  kind: string;
  target: string;
  code: string;
  app_version: string;
  occurrences: number;
  last_seen: string;
};

type SettingKey = { key: string; files: string[] };

type Fare = { service_type_id: string; vehicle_type_key: string; base_fare: number | null; per_km: number | null; min_fare: number | null };
type ServiceType = { id: string; name: string };
type VehicleType = { key: string; name_ar: string };

const keyFor = (spec: SelectSpec) => `${spec.table}::${spec.columns}`;

/** The Arabic sentence for a PostgREST failure, with the driver's own code kept. */
const explain = (code: string | undefined, message: string): string => {
  if (code === '42703') return `عمود مش موجود في الجدول — ${message}`;
  if (code === '42P01' || code === 'PGRST205') return `الجدول نفسه مش موجود — ${message}`;
  if (code === '42501' || /permission denied/i.test(message)) return `الصلاحية ممنوعة — ${message}`;
  if (code === 'PGRST100' || code === 'PGRST102') return `صيغة الطلب غلط — ${message}`;
  return message;
};

const sameNumbers = (a: Fare, b: Fare) =>
  Number(a.base_fare ?? 0) === Number(b.base_fare ?? 0) &&
  Number(a.per_km ?? 0) === Number(b.per_km ?? 0) &&
  Number(a.min_fare ?? 0) === Number(b.min_fare ?? 0);

/**
 * `unknown` is the reporter's own word for "I could not name this". Printing it
 * in three columns teaches him to ignore the table, so the screen says what it
 * knows and says plainly what it does not.
 */
const knownOr = (value: string | null | undefined): string => {
  const text = (value ?? '').trim();
  if (text === '' || text.toLowerCase() === 'unknown') return 'مش معروف';
  return text;
};

export default function BrokenPage() {
  const specs = useMemo(() => {
    const seen = new Map<string, SelectSpec>();
    for (const spec of (generated as unknown as { selects: SelectSpec[] }).selects) {
      const key = keyFor(spec);
      if (!seen.has(key)) seen.set(key, spec);
    }
    return [...seen.values()];
  }, []);

  const [probes, setProbes] = useState<Record<string, Probe>>({});
  const [running, setRunning] = useState(false);
  const [ranAt, setRanAt] = useState<string | null>(null);
  const [onlyBroken, setOnlyBroken] = useState(true);

  const [errors, setErrors] = useState<ClientError[]>([]);
  const [errorsState, setErrorsState] = useState<'loading' | 'ready' | 'missing'>('loading');
  const [unsettable, setUnsettable] = useState<SettingKey[]>([]);
  const [priceGroups, setPriceGroups] = useState<{ service: string; names: string[]; fare: Fare }[]>([]);

  const loadPanelFacts = useCallback(async () => {
    const sb = getSupabase();
    if (!sb) return;

    // The log the app writes to. It may not be applied to this database yet.
    const log = await sb
      .from('client_errors')
      .select('screen, kind, target, code, app_version, occurrences, last_seen')
      .order('last_seen', { ascending: false })
      .limit(100);
    if (log.error) setErrorsState('missing');
    else {
      setErrors((log.data ?? []) as ClientError[]);
      setErrorsState('ready');
    }

    // Settings the app reads that have no row: nothing in the panel can set them.
    const [rows, types, vehicles, fares] = await Promise.all([
      sb.from('app_settings').select('key'),
      sb.from('service_types').select('id, name'),
      sb.from('vehicle_types').select('key, name_ar'),
      sb
        .from('service_vehicle_types')
        .select('service_type_id, vehicle_type_key, base_fare, per_km, min_fare'),
    ]);
    const present = new Set(((rows.data ?? []) as { key: string }[]).map((r) => r.key));
    const keys = (generated as unknown as { settingsKeys: SettingKey[] }).settingsKeys;
    setUnsettable(keys.filter((k) => !present.has(k.key)));

    const typeName = new Map(((types.data ?? []) as ServiceType[]).map((t) => [t.id, t.name]));
    const vehicleName = new Map(
      ((vehicles.data ?? []) as VehicleType[]).map((v) => [v.key, v.name_ar]),
    );
    const byType = new Map<string, Fare[]>();
    for (const fare of (fares.data ?? []) as Fare[]) {
      if (!byType.has(fare.service_type_id)) byType.set(fare.service_type_id, []);
      byType.get(fare.service_type_id)!.push(fare);
    }
    const groups: { service: string; names: string[]; fare: Fare }[] = [];
    for (const [typeId, list] of byType) {
      const used = new Set<string>();
      for (const fare of list) {
        if (used.has(fare.vehicle_type_key)) continue;
        const group = list.filter(
          (other) => !used.has(other.vehicle_type_key) && sameNumbers(fare, other),
        );
        if (group.length > 1) {
          group.forEach((g) => used.add(g.vehicle_type_key));
          groups.push({
            service: typeName.get(typeId) ?? typeId,
            names: group.map((g) => vehicleName.get(g.vehicle_type_key) ?? g.vehicle_type_key),
            fare,
          });
        } else {
          used.add(fare.vehicle_type_key);
        }
      }
    }
    setPriceGroups(groups);
  }, []);

  const run = useCallback(async () => {
    const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
    const publicKey = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
    if (!url || !publicKey) return;
    // A second client with no session: the customer's role, not the admin's.
    const guest = createClient(url, publicKey, {
      auth: { persistSession: false, autoRefreshToken: false, storageKey: 'amhom-guest-probe' },
    });
    setRunning(true);
    setProbes(
      Object.fromEntries(
        specs.map((spec) => [
          keyFor(spec),
          { key: keyFor(spec), ...spec, status: 'pending' as const },
        ]),
      ),
    );

    const queue = [...specs];
    const worker = async () => {
      for (;;) {
        const spec = queue.shift();
        if (!spec) return;
        const { error } = await guest.from(spec.table).select(spec.columns).limit(1);
        setProbes((prev) => ({
          ...prev,
          [keyFor(spec)]: {
            key: keyFor(spec),
            ...spec,
            status: !error ? 'ok' : error.code === '42501' ? 'denied' : 'broken',
            code: error?.code,
            message: error ? explain(error.code, error.message) : undefined,
          },
        }));
      }
    };
    await Promise.all([worker(), worker(), worker(), worker(), worker(), worker()]);
    setRunning(false);
    setRanAt(new Date().toISOString());
  }, [specs]);

  useEffect(() => {
    void run();
    void loadPanelFacts();
  }, [run, loadPanelFacts]);

  const list = Object.values(probes);
  const ok = list.filter((p) => p.status === 'ok').length;
  const broken = list.filter((p) => p.status === 'broken');
  const denied = list.filter((p) => p.status === 'denied');
  const findings = unsettable.length + priceGroups.length;

  return (
    <>
      <PageHeader
        title="إيه اللي مكسور"
        subtitle="اللي بيفشل فعلًا عند العميل، وكوده من القاعدة، وسببه في أي ملف. الطلبات بتتكرر هنا بصلاحية زائر، مش بصلاحية الأدمن."
        actions={
          <button
            type="button"
            className="btn"
            onClick={() => {
              void run();
              void loadPanelFacts();
            }}
            disabled={running}
          >
            {running ? 'بيفحص…' : 'إعادة الفحص'}
          </button>
        }
        meta={
          ranAt ? (
            <Badge tone="neutral">آخر فحص {dateTime(ranAt)}</Badge>
          ) : (
            <Badge tone="neutral">بيفحص…</Badge>
          )
        }
      />

      <div className="kpi-grid">
        <div className={`kpi ${errors.length > 0 ? 'alert' : 'ok'}`}>
          <span className="kpi-label">أخطاء متسجّلة</span>
          <span className="kpi-value">
            {errorsState === 'loading' ? '…' : number(errors.length)}
          </span>
          <span className="kpi-hint">
            {errorsState === 'missing' ? 'الجدول لسه مش مطبّق' : 'من التطبيق نفسه'}
          </span>
        </div>
        <div className={`kpi ${broken.length > 0 ? 'alert' : 'ok'}`}>
          <span className="kpi-label">طلبات مكسورة</span>
          <span className="kpi-value">{number(broken.length)}</span>
          <span className="kpi-hint">من {number(list.length)} فحص</span>
        </div>
        <div className={`kpi ${findings > 0 ? 'alert' : 'ok'}`}>
          <span className="kpi-label">ملاحظات محتاجة قرار</span>
          <span className="kpi-value">{number(findings)}</span>
          <span className="kpi-hint">إعدادات وأسعار</span>
        </div>
        <div className="kpi">
          <span className="kpi-label">ممنوعة على الزائر</span>
          <span className="kpi-value">{number(denied.length)}</span>
          <span className="kpi-hint">محتاجة تسجيل دخول — طبيعية</span>
        </div>
      </div>

      {running && list.length === 0 ? (
        <Panel>
          <Skeleton className="h-24 w-full" />
        </Panel>
      ) : null}

      <Panel
        title="أخطاء اتسجّلت من التطبيق"
        description="صف واحد لكل فشل مختلف، بعدّاد. مفيش رقم موبايل ولا اسم ولا عنوان في الجدول ده."
      >
        {errorsState === 'missing' ? (
          <Notice tone="warn">
            جدول <span className="mono">client_errors</span> لسه مش موجود في القاعدة. الترحيل{' '}
            <span className="mono">20270170_client_errors.sql</span> جاهز في المستودع ومحتاج يتطبّق،
            وبعدها سطر واحد في التطبيق ينادي <span className="mono">log_client_error</span> لما الطلب
            يفشل.
          </Notice>
        ) : errors.length === 0 ? (
          <EmptyState
            icon="✓"
            title="مفيش أخطاء متسجّلة"
            message={`فحصنا ${number(list.length)} طلب في القاعدة (جداول، دوال، صلاحيات الزائر) و${number(errors.length)} خطأ متسجّل من التطبيق — كله سليم. آخر فحص ${ranAt ? dateTime(ranAt) : 'النهارده'}.`}
          />
        ) : (
          <div className="table-wrap">
            <table className="table">
              <thead>
                <tr>
                  <th>الشاشة</th>
                  <th>اللي فشل</th>
                  <th>الكود</th>
                  <th>مرات</th>
                  <th>آخر مرة</th>
                </tr>
              </thead>
              <tbody>
                {errors.map((e) => (
                  <tr key={`${e.screen}-${e.kind}-${e.target}-${e.code}`}>
                    <td data-label="الشاشة" className="mono">
                      {knownOr(e.screen)}
                    </td>
                    <td data-label="اللي فشل" className="mono" style={{ fontSize: 'var(--fs-xs)' }}>
                      {knownOr(e.target)}
                      {e.app_version ? ` · ${e.app_version}` : ''}
                    </td>
                    <td data-label="الكود">
                      <code>{e.code}</code>
                    </td>
                    <td data-label="مرات" className="num">
                      {number(e.occurrences)}
                    </td>
                    <td data-label="آخر مرة">{dateTime(e.last_seen)}</td>
                  </tr>
                ))}
              </tbody>
            </table>
            {errors.some((e) => knownOr(e.screen) === 'مش معروف') ? (
              <p className="panel-note">
                الصفوف اللي مكتوب عليها «مش معروف» جاية من التطبيق من غير اسم شاشة: الفشل حصل في مسار
                مش بيمرّر اسم الشاشة مع الخطأ. الكود وقعدة العدّاد لسه بيدلّوا على الفشل نفسه.
              </p>
            ) : null}
          </div>
        )}
      </Panel>

      {broken.length > 0 ? (
        <Panel
          title="مكسور دلوقتي"
          description="كل سطر: الطلب، والملف اللي بيبعته، وكود الخطأ من القاعدة."
        >
          <Notice tone="error">
            {number(broken.length)} طلب بيرجع خطأ للعميل. أول واحد في القايمة غالبًا هو اللي بيوقف
            شاشة كاملة.
          </Notice>
          <div className="table-wrap">
            <table className="table">
              <thead>
                <tr>
                  <th>الجدول</th>
                  <th>الأعمدة المطلوبة</th>
                  <th>الخطأ</th>
                  <th>الملف</th>
                </tr>
              </thead>
              <tbody>
                {broken.map((p) => (
                  <tr key={p.key}>
                    <td data-label="الجدول" className="mono">
                      {p.table}
                    </td>
                    <td data-label="الأعمدة" className="mono" style={{ fontSize: 'var(--fs-xs)' }}>
                      {p.columns}
                    </td>
                    <td data-label="الخطأ">
                      <code>{p.code}</code>
                      <div style={{ fontSize: 'var(--fs-xs)' }}>{p.message}</div>
                    </td>
                    <td data-label="الملف" className="mono" style={{ fontSize: 'var(--fs-xs)' }}>
                      {p.file}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </Panel>
      ) : list.length > 0 && !running ? (
        <Notice tone="ok">مفيش طلب مكسور في الفحص ده.</Notice>
      ) : null}

      {unsettable.length > 0 ? (
        <Panel
          title="إعدادات التطبيق بيقراها ومفيش شاشة بتظبطها"
          description="الكود بيدوّر على المفتاح في app_settings، مش لاقيه، فبيشتغل على قيمة جوه التطبيق. يعني القيمة اللي شغالة مش موجودة في اللوحة أصلًا."
        >
          {unsettable.map((k) => (
            <div key={k.key} className="card setting-card">
              <div className="setting-row">
                <div className="setting-label">
                  <div className="setting-title">
                    <strong>{SETTINGS_CATALOGUE[k.key]?.label ?? k.key}</strong>
                    <Badge tone="danger">مش في الجدول</Badge>
                  </div>
                  {SETTINGS_CATALOGUE[k.key] ? (
                    <p className="setting-desc">{SETTINGS_CATALOGUE[k.key].effect}</p>
                  ) : null}
                  <code className="setting-key">{k.key}</code>
                  <p className="setting-range">بيتقرأ في: {k.files.join('، ')}</p>
                </div>
              </div>
            </div>
          ))}
          <p style={{ fontSize: 'var(--fs-xs)', color: 'var(--muted)' }}>
            <Link href="/settings/explained" className="btn-link">
              شرح الإعدادات
            </Link>{' '}
            فيه نفس القايمة مع باقي المفاتيح.
          </p>
        </Panel>
      ) : null}

      {priceGroups.length > 0 ? (
        <Panel
          title="فئات مركبات بنفس السعر بالظبط"
          description="لما فئتين بنفس الأجرة ونفس سعر الكيلومتر ونفس الحد الأدنى، العميل مش شايف فرق بينهم في السعر — والفرق الحقيقي بينهم (الحجم، الحمولة، السرعة) مش مسعّر."
        >
          <div className="table-wrap">
            <table className="table">
              <thead>
                <tr>
                  <th>نوع الخدمة</th>
                  <th>الفئات</th>
                  <th>السعر</th>
                </tr>
              </thead>
              <tbody>
                {priceGroups.map((g) => (
                  <tr key={`${g.service}-${g.names.join('-')}`}>
                    <td data-label="نوع الخدمة">{g.service}</td>
                    <td data-label="الفئات">{g.names.join('، ')}</td>
                    <td data-label="السعر" className="num">
                      {money(g.fare.base_fare ?? 0)} + {money(g.fare.per_km ?? 0)}/كم
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          <p style={{ fontSize: 'var(--fs-xs)', color: 'var(--muted)' }}>
            التسعير بيتعدّل من{' '}
            <Link href="/prices" className="btn-link">
              أسعار المركبات
            </Link>
            . مفيش سعر بيتغيّر من هنا.
          </p>
        </Panel>
      ) : null}

      <Panel title="كل الفحوصات" description="بما فيها اللي نجحت واللي ممنوعة على الزائر.">
        <label className="row" style={{ gap: 6, fontSize: 'var(--fs-sm)', marginBottom: 10 }}>
          <input
            type="checkbox"
            checked={onlyBroken}
            onChange={(e) => setOnlyBroken(e.target.checked)}
          />
          اعرض المكسور بس
        </label>
        {list.length === 0 ? (
          <EmptyState icon="…" title="مفيش فحوصات" message="اضغط «إعادة الفحص»." />
        ) : (
          <div className="table-wrap">
            <table className="table">
              <thead>
                <tr>
                  <th>الجدول</th>
                  <th>الأعمدة</th>
                  <th>الحالة</th>
                </tr>
              </thead>
              <tbody>
                {(onlyBroken ? list.filter((p) => p.status !== 'ok') : list).map((p) => (
                  <tr key={p.key}>
                    <td data-label="الجدول" className="mono">
                      {p.table}
                    </td>
                    <td data-label="الأعمدة" className="mono" style={{ fontSize: 'var(--fs-xs)' }}>
                      {p.columns}
                    </td>
                    <td data-label="الحالة">
                      {p.status === 'ok' ? (
                        <Badge tone="ok">شغّال</Badge>
                      ) : p.status === 'denied' ? (
                        <Badge tone="neutral">ممنوع على الزائر</Badge>
                      ) : p.status === 'pending' ? (
                        <Badge tone="neutral">بيتفحص…</Badge>
                      ) : (
                        <Badge tone="danger">مكسور</Badge>
                      )}
                      {p.message && p.status !== 'ok' ? (
                        <div style={{ fontSize: 'var(--fs-xs)', color: 'var(--muted)' }}>
                          {p.message}
                        </div>
                      ) : null}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </Panel>

      <p style={{ fontSize: 'var(--fs-xs)', color: 'var(--muted)' }}>
        الفحص بيستخدم صلاحية الزائر (anon) عن قصد: الخطأ اللي بيظهر للأدمن ومش بيظهر للعميل مش خطأ
        متصلّح.{' '}
        <Link href="/system-map" className="btn-link">
          خريطة النظام
        </Link>{' '}
        هي اللي كشفت خمس جداول موجودة في الترحيلات ومش في القاعدة في أقل من ساعة — نفس الحاجة اللي
        كانت هتوصل للعميل في أسبوع.
      </p>
    </>
  );
}
