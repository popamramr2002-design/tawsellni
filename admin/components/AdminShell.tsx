'use client';

import Link from 'next/link';
import { usePathname } from 'next/navigation';
import { useEffect, useState, type ReactNode } from 'react';
import { getSupabase, isConfigured } from '@/lib/supabase';

type NavItem = { href: string; label: string; icon: string };
type NavGroup = { title: string; items: NavItem[] };

const NAV: NavGroup[] = [
  {
    title: 'التشغيل اليومي',
    items: [
      { href: '/', label: 'نظرة عامة', icon: '◎' },
      { href: '/orders', label: 'الطلبات المباشرة', icon: '🧾' },
      { href: '/emergency', label: 'طوارئ SOS', icon: '🆘' },
      { href: '/complaints', label: 'الشكاوى', icon: '💬' },
    ],
  },
  {
    title: 'الكتالوج والتسعير',
    items: [
      { href: '/services', label: 'الخدمات', icon: '🧩' },
      { href: '/pricing', label: 'التسعير والعمولة', icon: '💰' },
      { href: '/vehicles', label: 'المركبات', icon: '🚚' },
      { href: '/locations', label: 'المحافظات والمناطق', icon: '📍' },
      { href: '/coupons', label: 'كوبونات الخصم', icon: '🎟️' },
    ],
  },
  {
    title: 'المستخدمون',
    items: [
      { href: '/users', label: 'كل المستخدمين', icon: '👥' },
      { href: '/captains', label: 'الكباتن والمستويات', icon: '🚗' },
      { href: '/documents', label: 'مراجعة الوثائق', icon: '🪪' },
    ],
  },
  {
    title: 'المدارس',
    items: [
      { href: '/schools', label: 'المدارس والأسعار', icon: '🏫' },
      { href: '/schools/subscriptions', label: 'اشتراكات ومقاعد', icon: '🎒' },
    ],
  },
  {
    title: 'المال والتقارير',
    items: [
      { href: '/payments', label: 'مدفوعات المحفظة', icon: '💳' },
      { href: '/finance', label: 'التقارير المالية', icon: '📊' },
      { href: '/reports', label: 'تقارير المنصة', icon: '📈' },
    ],
  },
  {
    title: 'المحتوى والماركت',
    items: [
      { href: '/market', label: 'ماركت طازة', icon: '🛒' },
      { href: '/market-zones', label: 'مناطق طازة', icon: '🗺️' },
      { href: '/news', label: 'آخر الأخبار', icon: '📰' },
    ],
  },
  {
    title: 'الإعدادات',
    items: [
      { href: '/settings', label: 'إعدادات التطبيق', icon: '⚙️' },
      { href: '/security', label: 'الأمان والتحقق', icon: '🔐' },
      { href: '/levels', label: 'المستويات والعمولة', icon: '🏆' },
      { href: '/service-art', label: 'صور الخدمات', icon: '🖼️' },
    ],
  },
];

const ALL_ITEMS = NAV.flatMap((group) => group.items);

const isActive = (pathname: string, href: string): boolean =>
  href === '/' ? pathname === '/' : pathname === href || pathname === `${href}/edit`;

type Gate = 'loading' | 'signed_out' | 'forbidden' | 'error' | 'two_factor' | 'ready' | 'unconfigured';

export default function AdminShell({ children }: { children: ReactNode }) {
  const pathname = usePathname();
  const [gate, setGate] = useState<Gate>('loading');
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState<string | null>(null);
  const [profileError, setProfileError] = useState<string | null>(null);
  const [code, setCode] = useState('');

  useEffect(() => {
    if (!isConfigured()) {
      setGate('unconfigured');
      return;
    }
    const sb = getSupabase();
    if (!sb) return;

    let cancelled = false;
    const check = async () => {
      const { data } = await sb.auth.getSession();
      if (cancelled) return;
      if (!data.session) {
        setGate('signed_out');
        return;
      }
      const { data: profile, error: queryError } = await sb
        .from('users')
        .select('role')
        .eq('id', data.session.user.id)
        .maybeSingle();
      if (cancelled) return;
      setProfileError(queryError?.message ?? null);
      if (queryError) {
        setGate('error');
        return;
      }
      if (profile?.role !== 'admin') {
        setGate('forbidden');
        return;
      }

      // 0047: an admin who confirmed a second factor must have verified it
      // within the window. `admin_2fa_status()` uses the role-only helper, so it
      // answers even when `is_admin()` is currently false.
      const { data: statusRows, error: statusError } = await sb.rpc('admin_2fa_status');
      if (cancelled) return;
      if (!statusError) {
        const status = (Array.isArray(statusRows) ? statusRows[0] : statusRows) as
          | { confirmed?: boolean; verified?: boolean }
          | null;
        if (status?.confirmed && !status.verified) {
          setGate('two_factor');
          return;
        }
      }
      setGate('ready');
    };
    void check();

    const { data: sub } = sb.auth.onAuthStateChange(() => void check());
    return () => {
      cancelled = true;
      sub.subscription.unsubscribe();
    };
  }, []);

  const signIn = async () => {
    const sb = getSupabase();
    if (!sb) return;
    setBusy(true);
    setMessage(null);
    const { error } = await sb.auth.signInWithPassword({ email: email.trim(), password });
    setBusy(false);
    if (error) {
      setMessage('تعذّر تسجيل الدخول. تحقّق من البريد وكلمة المرور.');
      return;
    }
    window.location.reload();
  };

  const verifyCode = async () => {
    const sb = getSupabase();
    if (!sb) return;
    setBusy(true);
    setMessage(null);
    const { data, error } = await sb.rpc('admin_2fa_verify', { p_code: code.trim() });
    setBusy(false);
    if (error) {
      setMessage('تعذّر التحقق الآن. حاول مرة أخرى.');
      return;
    }
    const result = data as { ok?: boolean; attempts_left?: number } | null;
    if (result?.ok !== true) {
      const left = result?.attempts_left;
      setMessage(
        typeof left === 'number'
          ? `رمز غير صحيح أو منتهي. المحاولات المتبقية: ${left}`
          : 'رمز غير صحيح أو منتهي.',
      );
      return;
    }
    setCode('');
    window.location.reload();
  };

  if (gate === 'unconfigured') {
    return (
      <main className="main">
        <div className="alert error">
          لم يتم ضبط اتصال Supabase. أضف <code>NEXT_PUBLIC_SUPABASE_URL</code> و
          <code> NEXT_PUBLIC_SUPABASE_ANON_KEY</code> في ملف <code>.env.local</code> ثم أعد التشغيل.
        </div>
      </main>
    );
  }

  if (gate === 'loading') {
    return (
      <div className="login-wrap">
        <div className="login-card">جارٍ التحقق من الجلسة…</div>
      </div>
    );
  }

  if (gate === 'two_factor') {
    return (
      <div className="login-wrap">
        <div className="login-card">
          <div className="brand" style={{ color: 'var(--text)', padding: '0 0 10px' }}>
            <span className="logo">🔐</span> التحقق بخطوتين
          </div>
          <p style={{ fontSize: 13, color: 'var(--muted)', marginBottom: 12 }}>
            أدخل الرمز المكوّن من ٦ أرقام من تطبيق المصادقة، أو أحد رموز الاسترداد.
          </p>
          <div className="field">
            <label>رمز التحقق</label>
            <input
              value={code}
              onChange={(e) => setCode(e.target.value)}
              inputMode="numeric"
              autoComplete="one-time-code"
              dir="ltr"
              placeholder="123456"
              onKeyDown={(e) => {
                if (e.key === 'Enter') void verifyCode();
              }}
            />
          </div>
          {message ? <div className="alert error">{message}</div> : null}
          <button onClick={() => void verifyCode()} disabled={busy} style={{ width: '100%' }}>
            {busy ? 'جارٍ التحقق…' : 'تحقق'}
          </button>
          <button
            className="ghost"
            style={{ width: '100%', marginTop: 8 }}
            onClick={() => {
              void getSupabase()?.auth.signOut();
              window.location.reload();
            }}
          >
            تسجيل الخروج
          </button>
        </div>
      </div>
    );
  }

  if (gate === 'signed_out' || gate === 'forbidden' || gate === 'error') {
    return (
      <div className="login-wrap">
        <div className="login-card">
          <div className="brand" style={{ color: 'var(--text)', padding: '0 0 10px' }}>
            <span className="logo">🚕</span> توصّلني — لوحة التحكم
          </div>
          {gate === 'forbidden' ? (
            <div className="alert error">
              هذا الحساب لا يملك صلاحية الإدارة. اطلب من مسؤول النظام ترقية الدور إلى
              <code> admin </code> في جدول users.
            </div>
          ) : null}
          {gate === 'error' ? (
            <div className="alert error">
              تعذّر قراءة بيانات الحساب من قاعدة البيانات، فلم يتم التحقق من الدور.
              {profileError ? (
                <div dir="ltr" style={{ marginTop: 6, fontSize: 12, opacity: 0.85 }}>
                  {profileError}
                </div>
              ) : null}
            </div>
          ) : null}
          <div className="field">
            <label>البريد الإلكتروني</label>
            <input value={email} onChange={(e) => setEmail(e.target.value)} type="email" dir="ltr" />
          </div>
          <div className="field">
            <label>كلمة المرور</label>
            <input
              value={password}
              onChange={(e) => setPassword(e.target.value)}
              type="password"
              dir="ltr"
              onKeyDown={(e) => {
                if (e.key === 'Enter') void signIn();
              }}
            />
          </div>
          {message ? <div className="alert error">{message}</div> : null}
          <button onClick={() => void signIn()} disabled={busy} style={{ width: '100%' }}>
            {busy ? 'جارٍ الدخول…' : 'تسجيل الدخول'}
          </button>
          {gate === 'forbidden' || gate === 'error' ? (
            <button
              className="ghost"
              style={{ width: '100%', marginTop: 8 }}
              onClick={() => {
                void getSupabase()?.auth.signOut();
                window.location.reload();
              }}
            >
              تسجيل الخروج
            </button>
          ) : null}
        </div>
      </div>
    );
  }

  return (
    <>
      <nav className="mobile-nav">
        {ALL_ITEMS.map((item) => (
          <Link key={item.href} href={item.href}>
            {item.label}
          </Link>
        ))}
      </nav>
      <div className="layout">
        <aside className="sidebar">
          <div className="brand">
            <span className="logo">🚕</span>
            توصّلني
          </div>
          {NAV.map((group) => (
            <div key={group.title}>
              <div className="nav-group">{group.title}</div>
              {group.items.map((item) => (
                <Link
                  key={item.href}
                  href={item.href}
                  className={`nav-link${isActive(pathname, item.href) ? ' active' : ''}`}
                >
                  <span aria-hidden>{item.icon}</span>
                  {item.label}
                </Link>
              ))}
            </div>
          ))}
          <div style={{ marginTop: 20, borderTop: '1px solid rgba(255,255,255,0.12)', paddingTop: 12 }}>
            <button
              className="ghost"
              style={{ color: '#c6dde8', borderColor: 'rgba(255,255,255,0.2)', width: '100%' }}
              onClick={() => {
                void getSupabase()?.auth.signOut();
                window.location.reload();
              }}
            >
              تسجيل الخروج
            </button>
          </div>
        </aside>
        <main className="main">{children}</main>
      </div>
    </>
  );
}
