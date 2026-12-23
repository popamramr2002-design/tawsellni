'use client';

import { useCallback, useEffect, useState } from 'react';
import { getSupabase } from '@/lib/supabase';
import { Notice, PageHead } from '@/components/ui';

type Status = { enabled: boolean; confirmed: boolean; verified: boolean };
type Enrollment = { secret: string; otpauth_uri: string };

/**
 * Admin 2FA (migration 0047). Everything is a SECURITY DEFINER RPC: the TOTP
 * secret is generated, stored and checked in Postgres, and never appears in a
 * row the browser can read. This page only shows the secret once, at enrolment,
 * so it can be typed into an authenticator app.
 */
export default function SecurityPage() {
  const [status, setStatus] = useState<Status | null>(null);
  const [enrollment, setEnrollment] = useState<Enrollment | null>(null);
  const [codes, setCodes] = useState<string[]>([]);
  const [code, setCode] = useState('');
  const [busy, setBusy] = useState(false);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [message, setMessage] = useState<{ tone: 'ok' | 'error'; text: string } | null>(null);

  const load = useCallback(async () => {
    const sb = getSupabase();
    if (!sb) {
      setLoadError('لم يتم ضبط اتصال Supabase.');
      return;
    }
    const { data, error } = await sb.rpc('admin_2fa_status');
    if (error) {
      setLoadError(error.message);
      return;
    }
    const row = (Array.isArray(data) ? data[0] : data) as Status | null;
    setStatus(row ?? null);
    setLoadError(null);
  }, []);

  useEffect(() => {
    void load();
  }, [load]);

  const run = async (
    // `rpc()` returns a thenable Postgrest builder, not a Promise.
    action: () => PromiseLike<{ error: { message: string } | null; data: unknown }>,
    onOk: (data: unknown) => void,
    okText: string,
  ) => {
    setBusy(true);
    setMessage(null);
    try {
      const { data, error } = await action();
      if (error) {
        setMessage({ tone: 'error', text: error.message });
        return;
      }
      onOk(data);
      setMessage({ tone: 'ok', text: okText });
      await load();
    } finally {
      setBusy(false);
    }
  };

  const begin = async () => {
    const sb = getSupabase();
    if (!sb) return;
    await run(
      () => sb.rpc('admin_2fa_begin'),
      (data) => {
        const row = (Array.isArray(data) ? data[0] : data) as Enrollment | null;
        setEnrollment(row);
        setCodes([]);
      },
      'تم إنشاء المفتاح. أضفه إلى تطبيق المصادقة ثم أكّد برمز.',
    );
  };

  const confirm = async () => {
    const sb = getSupabase();
    if (!sb) return;
    await run(
      () => sb.rpc('admin_2fa_confirm', { p_code: code.trim() }),
      (data) => {
        setCodes(Array.isArray(data) ? (data as string[]) : []);
        setEnrollment(null);
        setCode('');
      },
      'تم تفعيل التحقق بخطوتين. احفظ رموز الاسترداد الآن — لن تُعرض مرة أخرى.',
    );
  };

  const verify = async () => {
    const sb = getSupabase();
    if (!sb) return;
    await run(
      () => sb.rpc('admin_2fa_verify', { p_code: code.trim() }),
      (data) => {
        const result = data as { ok?: boolean; attempts_left?: number } | null;
        if (result?.ok) setCode('');
        else {
          setMessage({
            tone: 'error',
            text: `رمز غير صحيح. المحاولات المتبقية: ${result?.attempts_left ?? 0}`,
          });
        }
      },
      'تم التحقق. الجلسة صالحة للوصول الإداري.',
    );
  };

  const disable = async () => {
    const sb = getSupabase();
    if (!sb) return;
    await run(
      () => sb.rpc('admin_2fa_disable', { p_code: code.trim() }),
      (data) => {
        if (data === true) {
          setCode('');
          setCodes([]);
        } else {
          setMessage({ tone: 'error', text: 'رمز غير صحيح — لم يتم الإيقاف.' });
        }
      },
      'تم إيقاف التحقق بخطوتين.',
    );
  };

  return (
    <>
      <PageHead
        title="الأمان والتحقق بخطوتين"
        subtitle="مطلوب لحساب الإدارة: التفعيل يحمي كل قراءة وكتابة إدارية، لا تسجيل الدخول فقط."
      />

      {loadError ? <Notice tone="error">{loadError}</Notice> : null}

      <div className="card" style={{ marginBottom: 16 }}>
        <h2 style={{ marginTop: 0, fontSize: 'var(--fs-md)' }}>الحالة</h2>
        {status === null ? (
          <p style={{ color: 'var(--muted)', fontSize: 'var(--fs-sm)' }}>جارٍ القراءة…</p>
        ) : (
          <ul style={{ margin: 0, paddingInlineStart: 18, fontSize: 'var(--fs-sm)', lineHeight: 2 }}>
            <li>مُفعّل: {status.enabled ? 'نعم' : 'لا'}</li>
            <li>المفتاح مؤكَّد: {status.confirmed ? 'نعم' : 'لا'}</li>
            <li>
              تم التحقق في آخر ١٢ ساعة: {status.verified ? 'نعم' : 'لا'}{' '}
              {status.confirmed && !status.verified ? (
                <strong style={{ color: 'var(--danger)' }}>— الوصول الإداري موقوف حتى التحقق</strong>
              ) : null}
            </li>
          </ul>
        )}
      </div>

      {message ? (
        <Notice tone={message.tone === 'ok' ? 'ok' : 'error'}>{message.text}</Notice>
      ) : null}

      {status && !status.confirmed ? (
        <div className="card" style={{ marginBottom: 16 }}>
          <h2 style={{ marginTop: 0, fontSize: 'var(--fs-md)' }}>التفعيل</h2>
          <p style={{ fontSize: 'var(--fs-sm)', color: 'var(--muted)' }}>
            أنشئ مفتاحًا، أضفه إلى Google Authenticator أو أي تطبيق TOTP، ثم أدخل الرمز
            المكوّن من ٦ أرقام. رموز الاسترداد تُعرض مرة واحدة بعد التأكيد.
          </p>
          <button onClick={() => void begin()} disabled={busy}>
            {busy ? 'جارٍ…' : 'إنشاء مفتاح جديد'}
          </button>

          {enrollment ? (
            <div style={{ marginTop: 14 }}>
              <div className="field">
                <label>المفتاح (أدخله يدويًا في التطبيق)</label>
                <input value={enrollment.secret} readOnly dir="ltr" />
              </div>
              <div className="field">
                <label>رابط otpauth</label>
                <input value={enrollment.otpauth_uri} readOnly dir="ltr" />
              </div>
              <div className="field">
                <label>رمز التأكيد</label>
                <input
                  value={code}
                  onChange={(e) => setCode(e.target.value)}
                  inputMode="numeric"
                  autoComplete="one-time-code"
                  dir="ltr"
                  placeholder="123456"
                />
              </div>
              <button onClick={() => void confirm()} disabled={busy || code.trim().length < 6}>
                تأكيد وتفعيل
              </button>
            </div>
          ) : null}
        </div>
      ) : null}

      {status?.confirmed ? (
        <div className="card" style={{ marginBottom: 16 }}>
          <h2 style={{ marginTop: 0, fontSize: 'var(--fs-md)' }}>
            {status.verified ? 'إيقاف التحقق' : 'تحقق الآن'}
          </h2>
          <p style={{ fontSize: 'var(--fs-sm)', color: 'var(--muted)' }}>
            {status.verified
              ? 'الإيقاف يحتاج رمزًا صالحًا أو رمز استرداد، فلا يستطيع من يملك كلمة المرور فقط تعطيل الحماية.'
              : 'الوصول الإداري موقوف حتى تُدخل رمزًا صالحًا. رمز استرداد واحد يقبل أيضًا.'}
          </p>
          <div className="field">
            <label>الرمز</label>
            <input
              value={code}
              onChange={(e) => setCode(e.target.value)}
              inputMode="numeric"
              autoComplete="one-time-code"
              dir="ltr"
              placeholder="123456"
            />
          </div>
          <div style={{ display: 'flex', gap: 8 }}>
            <button onClick={() => void verify()} disabled={busy || code.trim().length < 6}>
              تحقق
            </button>
            {status.verified ? (
              <button
                className="ghost"
                style={{ color: 'var(--danger)' }}
                onClick={() => void disable()}
                disabled={busy || code.trim().length < 6}
              >
                إيقاف التحقق بخطوتين
              </button>
            ) : null}
          </div>
        </div>
      ) : null}

      {codes.length > 0 ? (
        <div className="card">
          <h2 style={{ marginTop: 0, fontSize: 'var(--fs-md)' }}>رموز الاسترداد</h2>
          <Notice tone="warn">
            احفظها في مكان آمن الآن. كل رمز يعمل مرة واحدة، ولن تُعرض مرة أخرى.
          </Notice>
          <div
            dir="ltr"
            style={{
              display: 'grid',
              gridTemplateColumns: 'repeat(auto-fill, minmax(120px, 1fr))',
              gap: 8,
              marginTop: 12,
              fontFamily: 'monospace',
              fontSize: 'var(--fs-sm)',
            }}
          >
            {codes.map((item) => (
              <span key={item}>{item}</span>
            ))}
          </div>
        </div>
      ) : null}
    </>
  );
}
