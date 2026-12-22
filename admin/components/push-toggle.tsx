'use client';

import { useCallback, useEffect, useState } from 'react';
import { Badge, Panel, btnCls, cx, ghostCls } from '@/components/kit';
import { Notice } from '@/components/ui';
import { disablePush, enablePush, readPushStatus, type PushStatus } from '@/lib/push';

/**
 * «إشعارات الطلبات على الجهاز ده» — the card at the top of `/otp`.
 *
 * It only ever renders inside the admin frame, so it appears after he signs in,
 * and it never asks for permission on its own: the browser prompt fires from the
 * button, because Chrome treats a prompt outside a tap as a nuisance and blocks
 * the site for good after two ignored ones.
 *
 * What it says is the state of *this* device, not of the account: a second phone
 * subscribed from the same login is a separate row, and turning this one off
 * leaves the other one alone.
 */
export default function PushToggle() {
  const [status, setStatus] = useState<PushStatus | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState<{ tone: 'ok' | 'error' | 'warn'; text: string } | null>(null);

  const load = useCallback(() => {
    setError(null);
    readPushStatus()
      .then(setStatus)
      .catch((err: unknown) => {
        setStatus(null);
        setError(err instanceof Error ? err.message : 'تعذّر قراءة حالة الإشعارات.');
      });
  }, []);

  useEffect(load, [load]);

  const run = async (action: () => Promise<PushStatus>, done: string) => {
    setBusy(true);
    setMessage(null);
    try {
      setStatus(await action());
      setMessage({ tone: 'ok', text: done });
    } catch (err) {
      setMessage({ tone: 'error', text: err instanceof Error ? err.message : 'تعذّر تنفيذ الطلب.' });
      load();
    } finally {
      setBusy(false);
    }
  };

  const state = status?.state ?? null;

  return (
    <Panel
      title="إشعارات الطلبات على الجهاز ده"
      description="إشعار بيوصل على تليفونك أول ما سواق يطلب كود، حتى لو اللوحة مقفولة. التحديث كل 20 ثانية شغّال زي ما هو — ده مش بديله، ده أسرع منه."
      className="mt-4"
    >
      {error ? (
        <Notice tone="error">{error}</Notice>
      ) : (
        <div className="flex flex-wrap items-center justify-between gap-2">
          <span className="text-[13px] font-semibold text-ink">حالة الجهاز:</span>
          {status === null ? (
            <span className="text-[12px] text-muted">بنشوف الحالة…</span>
          ) : state === 'on' ? (
            <Badge tone="ok">مفعّل على الجهاز ده</Badge>
          ) : state === 'blocked' ? (
            <Badge tone="danger">مرفوض من المتصفح</Badge>
          ) : state === 'unconfigured' || state === 'unsupported' ? (
            <Badge tone="neutral">مش متاح هنا</Badge>
          ) : (
            <Badge tone="warn">مش مفعّل</Badge>
          )}
        </div>
      )}

      <div className="mt-3 flex flex-col gap-2">
        {state === 'on' ? (
          <>
            <p className="m-0 text-[11.5px] leading-relaxed text-muted">
              أي طلب كود جديد هيوصل هنا كإشعار، والضغط عليه بيفتح صفحة «أكواد الدخول» على طول.
            </p>
            <button
              type="button"
              className={cx(ghostCls, 'min-h-[48px] w-full')}
              disabled={busy}
              onClick={() => void run(disablePush, 'الإشعارات اتقفلت على الجهاز ده. التحديث كل 20 ثانية لسه شغّال.')}
            >
              {busy ? 'جارٍ الإيقاف…' : 'إيقاف الإشعارات على الجهاز ده'}
            </button>
          </>
        ) : null}

        {state === 'off' ? (
          <>
            <p className="m-0 text-[11.5px] leading-relaxed text-muted">
              دوس الزرار ده، ووافق على الإشعارات لما المتصفح يسألك. مرة واحدة بس لكل جهاز.
            </p>
            <button
              type="button"
              className={cx(btnCls, 'min-h-[48px] w-full text-[14px]')}
              disabled={busy}
              onClick={() => void run(enablePush, 'الإشعارات اتفعّلت على الجهاز ده. جرّب طلب كود من التطبيق عشان تتأكد.')}
            >
              {busy ? 'جارٍ التفعيل…' : 'شغّل الإشعارات على الجهاز ده'}
            </button>
          </>
        ) : null}

        {state === 'blocked' ? (
          <p className="m-0 text-[11.5px] leading-relaxed text-muted">
            المتصفح رافض الإشعارات للوحة. من Chrome: دوس على القفل جنب عنوان الصفحة ← «الإشعارات» ← «السماح»،
            وبعدين ارجع للصفحة دي وحدّثها.
          </p>
        ) : null}

        {state === 'unconfigured' ? (
          <p className="m-0 text-[11.5px] leading-relaxed text-muted">
            الإشعارات مش متظبّطة في نسخة اللوحة دي (مفتاح VAPID العام فاضي في الإعداد). راجع
            <span dir="ltr"> docs/PUSH_NOTIFICATIONS.md</span>.
          </p>
        ) : null}

        {state === 'unsupported' ? (
          <p className="m-0 text-[11.5px] leading-relaxed text-muted">
            المتصفح ده مش بيدعم إشعارات الويب. افتح اللوحة من Chrome على أندرويد، وثبّتها على الشاشة الرئيسية.
          </p>
        ) : null}
      </div>

      {message ? (
        <div className="mt-3">
          <Notice tone={message.tone}>{message.text}</Notice>
        </div>
      ) : null}

      {state === 'off' || state === 'on' ? (
        <p className="m-0 mt-3 text-[11px] leading-relaxed text-muted">
          أفضل نتيجة: ثبّت اللوحة على الشاشة الرئيسية من Chrome الأول (قائمة Chrome ← «إضافة إلى الشاشة
          الرئيسية»)، وبعدين فعّل الإشعارات من هنا.
        </p>
      ) : null}
    </Panel>
  );
}
