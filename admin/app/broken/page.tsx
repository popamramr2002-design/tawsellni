'use client';

import { useCallback, useEffect, useMemo, useState } from 'react';
import Link from 'next/link';
import { createClient } from '@supabase/supabase-js';
import generated from '@/lib/system-map.generated.json';
import { getSupabase } from '@/lib/supabase';
import { dateTime, number } from '@/lib/format';
import { Badge, EmptyState, PageHeader, Panel, Skeleton } from '@/components/kit';
import { Notice } from '@/components/ui';

/**
 * إيه اللي مكسور — الطلبات اللي بتفشل، وسببها من القاعدة.
 *
 * Tonight a customer opened a kitchen page and read «تعذّر التحميل — خطأ في
 * الخادم». The cause was one PostgREST error, `42703` — a column the query asked
 * for that the table does not have. Nothing in the panel could see it, and no log
 * existed to read it from.
 *
 * So this page does not read a log; it reproduces the failure. Every column list
 * the app asks for is in `lib/system-map.generated.json` (generated from the
 * app's own `.from(...).select(...)` calls), and the page replays each one
 * against the database as an anonymous visitor — the role the customer app uses
 * — and reports the exact error, the column, and the file that asks for it. A
 * check that passes as the signed-in admin and fails for a guest is not a
 * passing check.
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

const keyFor = (spec: SelectSpec) => `${spec.table}::${spec.columns}`;

/** The Arabic sentence for a PostgREST failure, with the driver's own code kept. */
const explain = (code: string | undefined, message: string): string => {
  if (code === '42703') return `عمود مش موجود في الجدول — ${message}`;
  if (code === '42P01' || code === 'PGRST205') return `الجدول نفسه مش موجود — ${message}`;
  if (code === '42501' || /permission denied/i.test(message)) return `الصلاحية ممنوعة — ${message}`;
  if (code === 'PGRST100' || code === 'PGRST102') return `صيغة الطلب غلط — ${message}`;
  return message;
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
  }, [run]);

  const list = Object.values(probes);
  const ok = list.filter((p) => p.status === 'ok').length;
  const broken = list.filter((p) => p.status === 'broken');
  const denied = list.filter((p) => p.status === 'denied');

  const healthCheck = async () => {
    const sb = getSupabase();
    if (!sb) return;
    const { error } = await sb.from('app_settings').select('key').limit(1);
    if (error) window.alert(`الاتصال بالقاعدة مش سليم: ${error.message}`);
    else window.alert('الاتصال بالقاعدة سليم.');
  };

  return (
    <>
      <PageHeader
        title="إيه اللي مكسور"
        subtitle="كل طلب في التطبيق بيتكرر هنا كزائر مجهول — نفس صلاحية العميل — والخطأ بيظهر بكوده وسببه."
        actions={
          <>
            <button type="button" className="btn btn-ghost" onClick={() => void healthCheck()}>
              فحص الاتصال
            </button>
            <button type="button" className="btn" onClick={() => void run()} disabled={running}>
              {running ? 'بيفحص…' : 'إعادة الفحص'}
            </button>
          </>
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
        <div className="kpi">
          <span className="kpi-label">طلبات مفحوصة</span>
          <span className="kpi-value">{number(list.length)}</span>
        </div>
        <div className={`kpi ${ok > 0 ? 'ok' : ''}`}>
          <span className="kpi-label">شغّالة</span>
          <span className="kpi-value">{number(ok)}</span>
        </div>
        <div className={`kpi ${broken.length > 0 ? 'alert' : 'ok'}`}>
          <span className="kpi-label">مكسورة</span>
          <span className="kpi-value">{number(broken.length)}</span>
          <span className="kpi-hint">العميل بيشوف رسالة خطأ</span>
        </div>
        <div className={`kpi ${denied.length > 0 ? 'alert' : 'ok'}`}>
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

      <Panel
        title="مفيش سجل أخطاء — ده المقترح"
        description="الصفحة دي بتعيد الطلب وبتشوف نتيجته. اللي مش بتقدر تعمله هو تقرا خطأ حصل امبارح، لأن مفيش حاجة بتسجّله."
      >
        <p style={{ fontSize: 'var(--fs-sm)', lineHeight: 1.9, marginTop: 0 }}>
          الحالة دلوقتي: مفيش جدول أخطاء، ومفيش دالة تسجيل. Sentry موجود في كود التطبيق لكن مربوط
          بمفتاح مش متظبّط، فالأخطاء بتضيع. أصغر حاجة تحل ده حاجتين:
        </p>
        <ol style={{ fontSize: 'var(--fs-sm)', lineHeight: 2, paddingInlineStart: 20 }}>
          <li>
            جدول <span className="mono">client_errors</span> فيه: الوقت، الشاشة، نوع الطلب، الجدول،
            كود الخطأ، نص الخطأ، وإصدار التطبيق.
          </li>
          <li>
            دالة <span className="mono">log_client_error(...)</span> بتكتب فيه، وبتحاول تسجّل مرة
            واحدة كل دقيقة لكل شاشة عشان ما تغرقش القاعدة.
          </li>
        </ol>
        <p style={{ fontSize: 'var(--fs-sm)', lineHeight: 1.9 }}>
          الجزء اللي محتاج كود في التطبيق نفسه هو سطر واحد في مكان واحد: لما الطلب يفشل، ينادي الدالة
          دي قبل ما يعرض «تعذّر التحميل». لحد ما ده يحصل، الصفحة دي بتكشف الأخطاء اللي لسه موجودة،
          مش اللي حصلت.
        </p>
        <p style={{ fontSize: 'var(--fs-xs)', color: 'var(--muted)' }}>
          الفحص بيستخدم صلاحية الزائر (anon) عن قصد: الخطأ اللي بيظهر للأدمن ومش بيظهر للعميل مش خطأ
          متصلّح. و{' '}
          <Link href="/system-map" className="btn-link">
            خريطة النظام
          </Link>{' '}
          فيها نفس الروابط من ناحية الجداول.
        </p>
      </Panel>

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
          <EmptyState icon="🧪" title="مفيش فحوصات" message="اضغط «إعادة الفحص»." />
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
    </>
  );
}
