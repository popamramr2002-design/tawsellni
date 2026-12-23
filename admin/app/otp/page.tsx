'use client';

import { useCallback, useEffect, useState } from 'react';
import { readSetting, writeSetting } from '@/lib/settings';
import { useAsync, usePolling } from '@/lib/use-async';
import {
  MANUAL_OTP_SETTING,
  OTP_LOGIN_SETTING,
  clockLabel,
  coverageHint,
  loadLockouts,
  loadPasswordCoverage,
  loadPendingOtp,
  lockoutLabel,
  markSent,
  readManualOtpEnabled,
  readOtpLoginEnabled,
  waitedLabel,
  whatsappLink,
  type LoginLockout,
  type PasswordCoverage,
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
  // The code-path switch and the two numbers that decide whether flipping it is
  // safe: how many accounts still have no password, and who is locked out now.
  const [otpLogin, setOtpLogin] = useState(true);
  const [otpSwitchReady, setOtpSwitchReady] = useState(false);
  const [otpBusy, setOtpBusy] = useState(false);
  const [coverage, setCoverage] = useState<PasswordCoverage | null>(null);
  const [lockouts, setLockouts] = useState<LoginLockout[]>([]);
  const [busy, setBusy] = useState(false);
  const [sendingId, setSendingId] = useState<string | null>(null);
  const [message, setMessage] = useState<Message | null>(null);
  const [now, setNow] = useState<number>(() => Date.now());

  // The two reports are best-effort: the page still works when the migration has
  // not been applied, and the switch then says so instead of guessing.
  const loadReports = useCallback(async () => {
    try {
      setCoverage(await loadPasswordCoverage());
    } catch {
      setCoverage(null);
    }
    try {
      setLockouts(await loadLockouts());
    } catch {
      setLockouts([]);
    }
  }, []);

  useEffect(() => {
    void loadReports();
  }, [loadReports]);

  const refresh = useCallback(() => {
    reload();
    void loadReports();
    setNow(Date.now());
  }, [reload, loadReports]);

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
    void readSetting<unknown>(OTP_LOGIN_SETTING, true)
      .then((raw) => {
        if (!alive) return;
        setOtpLogin(readOtpLoginEnabled(raw));
        setOtpSwitchReady(true);
      })
      .catch(() => {
        if (!alive) return;
        setOtpSwitchReady(true);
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

  const toggleOtpLogin = async (next: boolean) => {
    setOtpBusy(true);
    setMessage(null);
    try {
      await writeSetting(OTP_LOGIN_SETTING, next);
      setOtpLogin(next);
      setMessage({
        tone: next ? 'ok' : 'warn',
        text: next
          ? 'الكود رجع معروض على شاشة الدخول كطريقة تانية للدخول.'
          : coverage && coverage.withoutPassword > 0
            ? `الكود اتقفل. ${coverage.withoutPassword} حساب مالهمش كلمة مرور ومش هيقدروا يدخلوا لحد ما يحددوها.`
            : 'الكود اتقفل. الدخول بكلمة المرور بس، ومفيش حساب متأثر.',
      });
      void loadReports();
    } catch (err) {
      setMessage({ tone: 'error', text: err instanceof Error ? err.message : 'تعذّر حفظ الإعداد.' });
    } finally {
      setOtpBusy(false);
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
        subtitle="كل سواق طلب كود دخول بيظهر هنا. اضغط واتساب، ابعت الرسالة، وعلّم الطلب كمُرسل."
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
        title="الدخول بكود التحقق"
        description="مفتاح تاني، ومختلف عن اللي تحت: ده بيقول هل شاشة الدخول تعرض الكود أصلًا."
        className="otp-switch-card"
      >
        <Toggle
          checked={otpLogin}
          onChange={(next) => void toggleOtpLogin(next)}
          disabled={otpBusy || !otpSwitchReady}
          label="اعرض «الدخول بكود» على شاشة الدخول"
          hint={coverageHint(coverage, otpLogin)}
          testId="otp-login-toggle"
        />
        <p className="otp-note">
          الكود ستة أرقام، وصالح خمس دقائق (عشرة في الوضع اليدوي). لما المفتاح ده يتقفل، طلب الكود بيترفض من الخادم
          نفسه مش بس الشاشة، والدخول بكلمة المرور بس.
        </p>
      </Panel>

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

                <a
                  href={whatsappLink(row.phone, row.code)}
                  target="_blank"
                  rel="noopener noreferrer"
                  className="btn otp-send"
                >
                  <Icon name="message" size={18} /> فتح واتساب وإرسال الكود
                </a>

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

      {lockouts.length > 0 ? (
        <Panel
          title="داخلين مقفولين مؤقتًا"
          description="بعد محاولات غلط متكررة. القفل بيفتح لوحده، ومفيش حاجة تتعمل هنا غير إنك تطمن السواق."
        >
          <ul className="otp-lockouts">
            {lockouts.map((lock) => (
              <li key={`${lock.kind}:${lock.subject}`}>
                <span className="mono" dir="ltr">
                  {lockoutLabel(lock)}
                </span>
                <Badge tone="warn">{lock.failures} محاولة غلط</Badge>
              </li>
            ))}
          </ul>
        </Panel>
      ) : null}

      <p className="otp-note otp-foot">
        مفيش مزوّد رسائل في الطريق: الرسالة بتخرج من واتساب على تليفونك أنت. لو السواق قال مش واصل، ابعتله تاني من نفس
        الكارت أو خليه يطلب كود جديد.
      </p>
    </div>
  );
}
