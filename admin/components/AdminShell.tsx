'use client';

import Link from 'next/link';
import { usePathname, useRouter } from 'next/navigation';
import { useEffect, useMemo, useRef, useState, type ReactNode } from 'react';
import { getSupabase, isConfigured } from '@/lib/supabase';
import { ALL_NAV_ITEMS, NAV, isActive } from '@/lib/nav';
import { Icon } from '@/components/icons';
import { loadAdminNotifications, readNotificationIds } from '@/lib/admin-notifications';

type Gate = 'loading' | 'signed_out' | 'forbidden' | 'error' | 'two_factor' | 'ready' | 'unconfigured';

type Alerts = {
  complaints: number;
  docs: number;
  topups: number;
  withdrawals: number;
  otp: number;
};

const NO_ALERTS: Alerts = { complaints: 0, docs: 0, topups: 0, withdrawals: 0, otp: 0 };

const STORAGE = {
  collapsed: 'admin-sidebar-collapsed',
  theme: 'admin-theme',
  dir: 'admin-dir',
};

/**
 * The dashboard frame: a collapsible sidebar, a top bar (search, alerts, system
 * state, theme, direction, profile) and the page area.
 *
 * The auth gate below is unchanged from Step 11 — role check, then the 0047
 * second-factor window — because it is the only thing standing between a
 * signed-in captain and the admin tables.
 */
export default function AdminShell({ children }: { children: ReactNode }) {
  const pathname = usePathname();
  const router = useRouter();
  const [gate, setGate] = useState<Gate>('loading');
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState<string | null>(null);
  const [profileError, setProfileError] = useState<string | null>(null);
  const [code, setCode] = useState('');

  const [collapsed, setCollapsed] = useState(false);
  const [theme, setTheme] = useState<'dark' | 'light'>('light');
  const [dir, setDir] = useState<'rtl' | 'ltr'>('rtl');
  const [mobileOpen, setMobileOpen] = useState(false);
  const [query, setQuery] = useState('');
  const [alerts, setAlerts] = useState<Alerts>(NO_ALERTS);
  const [notificationCount, setNotificationCount] = useState(0);
  const [systemState, setSystemState] = useState<'online' | 'maintenance'>('online');
  const [openMenu, setOpenMenu] = useState<'alerts' | 'profile' | null>(null);
  const [adminEmail, setAdminEmail] = useState('');
  const searchRef = useRef<HTMLInputElement>(null);

  // ---- auth ---------------------------------------------------------------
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
      setAdminEmail(data.session.user.email ?? '');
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

  // ---- frame preferences --------------------------------------------------
  useEffect(() => {
    const savedCollapsed = window.localStorage.getItem(STORAGE.collapsed) === '1';
    const savedTheme = window.localStorage.getItem(STORAGE.theme);
    const savedDir = window.localStorage.getItem(STORAGE.dir);
    setCollapsed(savedCollapsed);
    if (savedTheme === 'light' || savedTheme === 'dark') setTheme(savedTheme);
    if (savedDir === 'ltr' || savedDir === 'rtl') setDir(savedDir);
  }, []);

  useEffect(() => {
    document.documentElement.dataset.theme = theme;
    window.localStorage.setItem(STORAGE.theme, theme);
  }, [theme]);

  useEffect(() => {
    document.documentElement.dir = dir;
    document.documentElement.lang = dir === 'rtl' ? 'ar' : 'en';
    window.localStorage.setItem(STORAGE.dir, dir);
  }, [dir]);

  useEffect(() => {
    window.localStorage.setItem(STORAGE.collapsed, collapsed ? '1' : '0');
  }, [collapsed]);

  useEffect(() => {
    setMobileOpen(false);
    setOpenMenu(null);
  }, [pathname]);

  // ---- live header data ---------------------------------------------------
  useEffect(() => {
    if (gate !== 'ready') return;
    const sb = getSupabase();
    if (!sb) return;
    let alive = true;
    const load = async () => {
      const [{ data: overview }, { data: state }, { data: manualOtp }] = await Promise.all([
        sb.rpc('admin_overview'),
        sb.from('app_settings').select('value').eq('key', 'system_state').maybeSingle(),
        // Manual OTP: the requests waiting for the owner to send the code. The
        // RPC is admin-only and answers an empty list everywhere else, and a
        // project without 20270104 just errors into `null`.
        sb.rpc('admin_manual_otp_pending'),
      ]);
      if (!alive) return;
      const row = (overview ?? {}) as Record<string, number>;
      setAlerts({
        complaints: Number(row.open_complaints ?? 0),
        docs: Number(row.pending_docs ?? 0),
        topups: Number(row.pending_topups ?? 0),
        withdrawals: Number(row.pending_withdrawals ?? 0),
        otp: Array.isArray(manualOtp) ? manualOtp.length : 0,
      });
      const value = state?.value as unknown;
      setSystemState(value === 'maintenance' ? 'maintenance' : 'online');
      void loadAdminNotifications()
        .then((rows) => {
          if (!alive) return;
          const read = readNotificationIds();
          setNotificationCount(rows.filter((row) => !read.has(row.id)).length);
        })
        .catch(() => {
          if (!alive) return;
          setNotificationCount(0);
        });
    };
    void load();
    const id = window.setInterval(() => void load(), 60_000);
    return () => {
      alive = false;
      window.clearInterval(id);
    };
  }, [gate, pathname]);

  useEffect(() => {
    const onKey = (event: KeyboardEvent) => {
      if ((event.ctrlKey || event.metaKey) && event.key.toLowerCase() === 'k') {
        event.preventDefault();
        searchRef.current?.focus();
      }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, []);

  const alertCount = alerts.complaints + alerts.docs + alerts.topups + alerts.withdrawals + alerts.otp;

  const searchHits = useMemo(() => {
    const q = query.trim().toLowerCase();
    if (!q) return [];
    return ALL_NAV_ITEMS.filter((item) =>
      `${item.label} ${item.keywords ?? ''} ${item.href}`.toLowerCase().includes(q),
    ).slice(0, 7);
  }, [query]);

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
            <span className="logo">🛵</span> عمهم — لوحة التحكم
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

  const signOut = () => {
    void getSupabase()?.auth.signOut();
    window.location.reload();
  };

  return (
    <div className="shell" data-collapsed={collapsed}>
      {mobileOpen ? <button className="shell-scrim" aria-label="إغلاق القائمة" onClick={() => setMobileOpen(false)} /> : null}

      <aside className="sidebar" data-open={mobileOpen}>
        <div className="sidebar-brand">
          <span className="logo">🛵</span>
          {collapsed ? null : (
            <span className="sidebar-brand-text">
              عمهم
              <small>لوحة التحكم</small>
            </span>
          )}
          <button
            type="button"
            className="icon-btn sidebar-collapse"
            aria-label={collapsed ? 'توسيع القائمة' : 'طي القائمة'}
            onClick={() => setCollapsed((value) => !value)}
          >
            <Icon name="panel" size={16} />
          </button>
        </div>

        <nav className="sidebar-nav">
          {NAV.map((group) => (
            <div key={group.id} className="nav-section">
              {collapsed ? <div className="nav-divider" /> : <div className="nav-group">{group.title}</div>}
              {group.items.map((item) => (
                <Link
                  key={item.href}
                  href={item.href}
                  title={collapsed ? item.label : undefined}
                  className={`nav-link${isActive(pathname, item.href) ? ' active' : ''}`}
                >
                  <span className="nav-icon">
                    <Icon name={item.icon} size={17} />
                  </span>
                  {collapsed ? null : <span className="nav-text">{item.label}</span>}
                  {item.href === '/notifications' && notificationCount > 0 ? (
                    <span className="badge-dot">{notificationCount}</span>
                  ) : null}
                  {item.href === '/otp' && alerts.otp > 0 ? (
                    <span className="badge-dot">{alerts.otp}</span>
                  ) : null}
                </Link>
              ))}
            </div>
          ))}
        </nav>

        <div className="sidebar-foot">
          <button className="ghost sidebar-signout" onClick={signOut} title="تسجيل الخروج">
            <Icon name="logout" size={16} />
            {collapsed ? null : <span>تسجيل الخروج</span>}
          </button>
        </div>
      </aside>

      <div className="shell-body">
        <header className="topbar">
          <button
            type="button"
            className="icon-btn topbar-burger"
            aria-label="القائمة"
            onClick={() => setMobileOpen((open) => !open)}
          >
            <Icon name="panel" size={18} />
          </button>

          <div className="searchbox">
            <Icon name="search" size={16} />
            <input
              ref={searchRef}
              value={query}
              onChange={(e) => setQuery(e.target.value)}
              placeholder="ابحث عن صفحة أو إعداد… (Ctrl+K)"
              aria-label="بحث في الصفحات"
              onKeyDown={(event) => {
                if (event.key === 'Enter' && searchHits[0]) {
                  router.push(searchHits[0].href);
                  setQuery('');
                }
                if (event.key === 'Escape') setQuery('');
              }}
            />
            {searchHits.length > 0 ? (
              <ul className="search-results">
                {searchHits.map((hit) => (
                  <li key={hit.href}>
                    <Link href={hit.href} onClick={() => setQuery('')}>
                      <Icon name={hit.icon} size={15} />
                      <span>{hit.label}</span>
                      <code>{hit.href}</code>
                    </Link>
                  </li>
                ))}
              </ul>
            ) : null}
          </div>

          <Link
            href="/control"
            className={`status-pill ${systemState}`}
            title="حالة التطبيق — تُضبط من مركز التحكم"
          >
            <span className="dot" />
            {systemState === 'online' ? 'التطبيق يعمل' : 'وضع الصيانة'}
          </Link>

          <div className="topbar-actions">
            <div className="menu-wrap">
              <button
                type="button"
                className="icon-btn"
                aria-label="الإشعارات"
                aria-expanded={openMenu === 'alerts'}
                onClick={() => setOpenMenu(openMenu === 'alerts' ? null : 'alerts')}
              >
                <Icon name="bell" size={18} />
                {alertCount > 0 ? <span className="badge-dot">{alertCount}</span> : null}
              </button>
              {openMenu === 'alerts' ? (
                <div className="menu-panel">
                  <div className="menu-head">تحتاج قرارك</div>
                  {[
                    { label: 'أكواد دخول مستنية الإرسال', value: alerts.otp, href: '/otp' },
                    { label: 'مدفوعات بانتظار المراجعة', value: alerts.topups, href: '/payments' },
                    { label: 'سحوبات بانتظار التحويل', value: alerts.withdrawals, href: '/payments' },
                    { label: 'وثائق كباتن', value: alerts.docs, href: '/documents' },
                    { label: 'شكاوى مفتوحة', value: alerts.complaints, href: '/complaints' },
                  ].map((row) => (
                    <Link key={row.label} href={row.href} className="menu-row">
                      <span>{row.label}</span>
                      <strong>{row.value}</strong>
                    </Link>
                  ))}
                </div>
              ) : null}
            </div>

            <button
              type="button"
              className="icon-btn"
              aria-label={theme === 'dark' ? 'الوضع النهاري' : 'الوضع الليلي'}
              onClick={() => setTheme(theme === 'dark' ? 'light' : 'dark')}
            >
              <Icon name={theme === 'dark' ? 'sun' : 'moon'} size={18} />
            </button>

            <button
              type="button"
              className="lang-btn"
              aria-label="تبديل اتجاه الواجهة"
              onClick={() => setDir(dir === 'rtl' ? 'ltr' : 'rtl')}
            >
              {dir === 'rtl' ? 'RTL' : 'LTR'}
            </button>

            <div className="menu-wrap">
              <button
                type="button"
                className="profile-btn"
                aria-expanded={openMenu === 'profile'}
                onClick={() => setOpenMenu(openMenu === 'profile' ? null : 'profile')}
              >
                <span className="avatar">{(adminEmail[0] ?? 'A').toUpperCase()}</span>
                <span className="profile-text">
                  <strong>{adminEmail.split('@')[0] || 'أدمن'}</strong>
                  <small>أدمن رئيسي</small>
                </span>
              </button>
              {openMenu === 'profile' ? (
                <div className="menu-panel">
                  <div className="menu-head">{adminEmail || 'أدمن'}</div>
                  <Link href="/security" className="menu-row">
                    <span>الأمان والتحقق بخطوتين</span>
                  </Link>
                  <Link href="/settings" className="menu-row">
                    <span>إعدادات التطبيق</span>
                  </Link>
                  <button type="button" className="menu-row danger" onClick={signOut}>
                    تسجيل الخروج
                  </button>
                </div>
              ) : null}
            </div>
          </div>
        </header>

        <main className="main">{children}</main>
      </div>
    </div>
  );
}
