'use client';

import { useCallback, useEffect, useState } from 'react';
import { readSetting, writeSetting } from '@/lib/settings';
import { useAsync, usePolling } from '@/lib/use-async';
import {
  MANUAL_OTP_SETTING,
  clockLabel,
  loadPendingOtp,
  markSent,
  readManualOtpEnabled,
  waitedLabel,
  whatsappLink,
  type PendingOtp,
} from '@/lib/manual-otp';
import { Badge, EmptyState, ErrorState, Panel, SkeletonTable, Toggle, btnCls, cx, ghostCls } from '@/components/kit';
import { Icon } from '@/components/icons';
import { Notice } from '@/components/ui';
import PushToggle from '@/components/push-toggle';

type Message = { tone: 'ok' | 'error' | 'warn'; text: string };

/**
 * Manual WhatsApp OTP — the page the owner keeps open on his phone.
 *
 * One switch stops Meta completely; every driver who asks for a code lands here
 * with his phone, the code, how long he has been waiting, and one big button that
 * opens WhatsApp on that number with the message already typed. The list
 * refreshes itself, because he is not going to pull to refresh on a scooter
 * queue. Everything is one column of full-width taps, sized for a thumb.
 */
export default function ManualOtpPage() {
  const { data, loading, error, reload } = useAsync(loadPendingOtp, []);
  const [enabled, setEnabled] = useState(false);
  const [switchReady, setSwitchReady] = useState(false);
  const [busy, setBusy] = useState(false);
  const [sendingId, setSendingId] = useState<string | null>(null);
  const [message, setMessage] = useState<Message | null>(null);
  const [now, setNow] = useState<number>(() => Date.now());

  const refresh = useCallback(() => {
    reload();
    setNow(Date.now());
  }, [reload]);

  useEffect(() => {
    let alive = true;
    void readSetting<unknown>(MANUAL_OTP_SETTING, false)
      .then((raw) => {
        if (!alive) return;
        setEnabled(readManualOtpEnabled(raw));
        setSwitchReady(true);
      })
      .catch(() => {
        if (!alive) return;
        setSwitchReady(true);
      });
    return () => {
      alive = false;
    };
  }, []);

  // A waiting driver is a person on the other side of the phone: the page keeps
  // itself current every 20 seconds instead of asking the owner to refresh.
  usePolling(refresh, 20_000);

  const toggle = async (next: boolean) => {
    setBusy(true);
    setMessage(null);
    try {
      await writeSetting(MANUAL_OTP_SETTING, next);
      setEnabled(next);
      setMessage({
        tone: 'ok',
        text: next
          ? 'الوضع اليدوي مفتوح. طلبات الدخول هتستنّاك هنا، وMeta مش هيتكلم خالص.'
          : 'الوضع اليدوي مقفول. الإرسال التلقائي عبر Meta رجع زي ما كان بالظبط.',
      });
      refresh();
    } catch (err) {
      setMessage({ tone: 'error', text: err instanceof Error ? err.message : 'تعذّر حفظ الإعداد.' });
    } finally {
      setBusy(false);
    }
  };

  const mark = async (row: PendingOtp) => {
    setSendingId(row.id);
    setMessage(null);
    try {
      const updated = await markSent(row.id);
      if (!updated) {
        setMessage({ tone: 'warn', text: 'الطلب اتغيّر قبل ما نسجّله — الكود يمكن يكون اتستخدم أو انتهى.' });
      }
      refresh();
    } catch (err) {
      setMessage({ tone: 'error', text: err instanceof Error ? err.message : 'تعذّر تحديث الطلب.' });
    } finally {
      setSendingId(null);
    }
  };

  const pending = data ?? [];

  return (
    <div className="mx-auto w-full max-w-2xl">
      <header className="mb-4 border-b border-line/70 pb-4">
        <h1 className="m-0 text-[22px] font-bold leading-tight text-ink">أكواد الدخول</h1>
        <p className="m-0 mt-1.5 text-[12.5px] leading-relaxed text-muted">
          طلبات الدخول اللي مستنية منك كود. اضغط زر واتساب، ابعت الرسالة، وبعدها علّم الطلب كمُرسل.
        </p>
      </header>

      {message ? <Notice tone={message.tone}>{message.text}</Notice> : null}

      {/* Push first: the alert has to reach him before he opens the page, and
          this card is the only place the panel is allowed to ask for it. */}
      <PushToggle />

      <Panel
        title="وضع الإرسال اليدوي"
        description="مفتاح واحد. مقفول افتراضيًا، ولما تقفله الإرسال التلقائي عبر Meta يرجع كما هو."
      >
        <Toggle
          checked={enabled}
          onChange={(next) => void toggle(next)}
          disabled={busy || !switchReady}
          label="إرسال أكواد الدخول يدويًا من واتساب"
          hint={
            enabled
              ? 'مفتوح: التطبيق بيسجّل الطلب هنا، وأنت اللي بتبعت الكود. صفر تكلفة وصفر انتظار لموافقة Meta.'
              : 'مقفول: الكود بيتبعت تلقائيًا عبر Meta زي ما كان. سيبه مقفول لما حساب واتساب بزنس يتوافق.'
          }
          testId="manual-otp-toggle"
        />
        <p className="m-0 mt-2 text-[11.5px] leading-relaxed text-muted">
          الكود صالح 10 دقائق ومستخدم مرة واحدة. لو السواق طلب كود جديد، الكود القديم بيلغي نفسه وبيظهر هنا مكانه.
        </p>
      </Panel>

      <div className="mt-4 flex items-center justify-between gap-2">
        <h2 className="m-0 text-[15px] font-bold text-ink">
          الطلبات المستنية
          {pending.length > 0 ? <span className="mr-1.5 text-muted">({pending.length})</span> : null}
        </h2>
        <button
          type="button"
          className={cx(ghostCls, 'min-h-[44px]')}
          onClick={refresh}
          disabled={loading}
        >
          <Icon name="chart" size={15} /> تحديث
        </button>
      </div>

      <div className="mt-3">
        {loading && pending.length === 0 ? (
          <SkeletonTable rows={2} cols={2} />
        ) : error ? (
          <ErrorState message={error} onRetry={refresh} />
        ) : pending.length === 0 ? (
          <EmptyState
            icon="💬"
            title="مفيش طلبات مستنية"
            message={
              enabled
                ? 'أول ما سواق يطلب كود، هيظهر هنا في نفس اللحظة تقريبًا — الصفحة بتحدّث نفسها.'
                : 'الوضع اليدوي مقفول، فالأكواد بتتبعت تلقائيًا عبر Meta. افتح المفتاح فوق لو عايز تبعتهم بنفسك.'
            }
          />
        ) : (
          <div className="grid grid-cols-1 gap-3">
            {pending.map((row) => (
              <article
                key={row.id}
                className={cx(
                  'flex flex-col gap-3 rounded-2xl border p-4',
                  row.sentAt ? 'border-line bg-surface2/40' : 'border-brand/40 bg-surface shadow-card',
                )}
              >
                <div className="flex items-start justify-between gap-2">
                  <div className="flex min-w-0 flex-col gap-0.5">
                    <a
                      href={`tel:${row.phone}`}
                      dir="ltr"
                      className="mono -my-1 flex min-h-[44px] items-center truncate text-[17px] font-bold text-ink no-underline"
                    >
                      {row.phone || '—'}
                    </a>
                    <span className="text-[11.5px] text-muted">مستني: {waitedLabel(row.createdAt, now)}</span>
                  </div>
                  {row.sentAt ? (
                    <Badge tone="ok">مُرسل {clockLabel(row.sentAt)}</Badge>
                  ) : (
                    <Badge tone="warn">لسه ما اتبعتش</Badge>
                  )}
                </div>

                <div className="flex items-center justify-between gap-3 rounded-xl border border-line bg-[#0d1626] px-3 py-2">
                  <span className="text-[11px] font-semibold text-muted">الكود</span>
                  <span dir="ltr" className="mono text-[26px] font-bold leading-none tracking-[0.35em] text-ink">
                    {row.code || '—'}
                  </span>
                </div>

                <a
                  href={whatsappLink(row.phone, row.code)}
                  target="_blank"
                  rel="noopener noreferrer"
                  className={cx(btnCls, 'min-h-[56px] w-full text-[15px]')}
                >
                  <Icon name="message" size={18} /> فتح واتساب وإرسال الكود
                </a>

                <button
                  type="button"
                  className={cx(ghostCls, 'min-h-[48px] w-full')}
                  onClick={() => void mark(row)}
                  disabled={sendingId === row.id || row.sentAt != null}
                >
                  {row.sentAt ? 'تم الإرسال ✓' : sendingId === row.id ? 'جارٍ التسجيل…' : 'علّم كمُرسل'}
                </button>
              </article>
            ))}
          </div>
        )}
      </div>

      <p className="mt-4 text-[11px] leading-relaxed text-muted">
        مفيش مزوّد رسائل في الطريق: الرسالة بتخرج من واتساب على تليفونك أنت. لو السواق قال مش واصل، ابعتله تاني من نفس الكارت
        أو خليه يطلب كود جديد.
      </p>
    </div>
  );
}
