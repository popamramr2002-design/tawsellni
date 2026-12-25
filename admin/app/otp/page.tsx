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
import {
  Badge,
  EmptyState,
  ErrorState,
  PageHeader,
  Panel,
  SkeletonTable,
  Toggle,
  cx,
  ghostCls,
} from '@/components/kit';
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

  const unsent = pending.filter((row) => !row.sentAt).length;
  const oldest = pending.reduce<PendingOtp | null>((worst, row) => {
    if (row.sentAt) return worst;
    if (!worst) return row;
    return new Date(row.createdAt) < new Date(worst.createdAt) ? row : worst;
  }, null);

  return (
    <div className="otp-page">
      <PageHeader
        title="أكواد الدخول"
        subtitle="كل دور طلب كود دخول بيظهر هنا — عميل، كابتن، طباخة، أو مندوب. اضغط الزرار، ابعت الكود على رقمه، وعلّم الطلب كمُرسل."
        actions={
          <button type="button" className={ghostCls} onClick={refresh} disabled={loading}>
            <Icon name="chart" size={15} /> {loading ? 'جارٍ التحديث…' : 'تحديث'}
          </button>
        }
        meta={
          <>
            <Badge tone={unsent > 0 ? 'warn' : 'neutral'}>
              {unsent > 0 ? `${unsent} مستني الإرسال` : 'مفيش طلبات مستنية'}
            </Badge>
            {oldest ? <Badge tone="neutral">أطول انتظار: {waitedLabel(oldest.createdAt, now)}</Badge> : null}
            <Badge tone="neutral">الصفحة بتحدّث نفسها كل ٢٠ ثانية</Badge>
          </>
        }
      />

      {message ? <Notice tone={message.tone}>{message.text}</Notice> : null}

      {/* Push first: the alert has to reach him before he opens the page, and
          this card is the only place the panel is allowed to ask for it. */}
      <PushToggle />

      <Panel
        title="وضع الإرسال اليدوي"
        description="مفتاح واحد. مقفول افتراضيًا، ولما تقفله الإرسال التلقائي عبر Meta يرجع كما هو."
        className="otp-switch-card"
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
        <p className="otp-note">
          الكود صالح ١٠ دقائق ومستخدم مرة واحدة. لو السواق طلب كود جديد، الكود القديم بيلغي نفسه وبيظهر هنا مكانه.
        </p>
      </Panel>

      <section className="otp-list" aria-label="الطلبات المستنية">
        <div className="otp-list-head">
          <h2>
            الطلبات المستنية
            {pending.length > 0 ? <span> ({pending.length})</span> : null}
          </h2>
        </div>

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
          <div className="otp-cards">
            {pending.map((row) => (
              <article key={row.id} className={cx('otp-card', row.sentAt ? 'is-sent' : 'is-waiting')}>
                <div className="otp-card-head">
                  <div className="otp-who">
                    <a href={`tel:${row.phone}`} dir="ltr" className="otp-phone mono">
                      {row.phone || '—'}
                    </a>
                    <span className="otp-wait">مستني: {waitedLabel(row.createdAt, now)}</span>
                    <Badge tone={row.channel === 'sms' ? 'info' : 'neutral'}>
                      {row.channel === 'sms' ? 'رسالة نصية' : 'واتساب'}
                    </Badge>
                  </div>
                  {row.sentAt ? (
                    <Badge tone="ok">مُرسل {clockLabel(row.sentAt)}</Badge>
                  ) : (
                    <Badge tone="warn">لسه ما اتبعتش</Badge>
                  )}
                </div>

                <div className="otp-code">
                  <span>الكود</span>
                  <b dir="ltr">{row.code || '—'}</b>
                </div>

                {row.channel === 'sms' ? (
                  <p className="m-0 text-xs text-muted">
                    الطلب اتسجل على قناة الرسائل النصية، فمفيش رسالة واتساب تبعتها. الكود فوق لو حبيت توصّله بنفسك.
                  </p>
                ) : (
                  <a
                    href={whatsappLink(row.phone, row.code)}
                    target="_blank"
                    rel="noopener noreferrer"
                    className="btn otp-send"
                  >
                    <Icon name="message" size={18} /> فتح واتساب وإرسال الكود
                  </a>
                )}

                <button
                  type="button"
                  className="btn btn-ghost otp-mark"
                  onClick={() => void mark(row)}
                  disabled={sendingId === row.id || row.sentAt != null}
                >
                  {row.sentAt ? 'تم الإرسال ✓' : sendingId === row.id ? 'جارٍ التسجيل…' : 'علّم كمُرسل'}
                </button>
              </article>
            ))}
          </div>
        )}
      </section>

      <p className="otp-note otp-foot">
        مفيش مزوّد رسائل في الطريق: الرسالة بتخرج من تليفونك أنت على الرقم اللي فوق. لو السواق قال مش واصل، ابعتله تاني من نفس
        الكارت أو خليه يطلب كود جديد.
      </p>
    </div>
  );
}
