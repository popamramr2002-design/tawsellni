'use client';

import Link from 'next/link';
import { usePathname, useRouter } from 'next/navigation';
import { useCallback, useEffect, useMemo, useRef, useState, type ReactNode } from 'react';
import { getSupabase, isConfigured } from '@/lib/supabase';
import {
  ALL_NAV_ITEMS,
  NAV,
  PINNED,
  RATINGS_NAV,
  REVIEWER_NAV,
  isActive,
  pageTitle,
  type NavBadge,
} from '@/lib/nav';
import { Icon } from '@/components/icons';
import { loadAdminNotifications, readNotificationIds } from '@/lib/admin-notifications';
import { setNumberSystem } from '@/lib/format';
import { readSetting } from '@/lib/settings';

type Gate = 'loading' | 'signed_out' | 'forbidden' | 'error' | 'two_factor' | 'ready' | 'unconfigured';

type Alerts = {
  complaints: number;
  docs: number;
  topups: number;
  withdrawals: number;
  otp: number;
  ratings: number;
};

const NO_ALERTS: Alerts = { complaints: 0, docs: 0, topups: 0, withdrawals: 0, otp: 0, ratings: 0 };

const STORAGE = {
  collapsed: 'admin-sidebar-collapsed',
  theme: 'admin-theme',
  dir: 'admin-dir',
};

/**
 * The frame: a drawer that is the primary navigation on a phone, a top bar
 * that always says where he is and what is waiting, and one place for the
 * codes page because that is the page he opens all day.
 *
 * The auth gate is unchanged from Step 11 — role check, then the 0047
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
  // «الأمن»: a staff account flagged `users.ratings_reviewer` that is not an
  // admin. He opens the ratings queue and nothing else.
  const [reviewerOnly, setReviewerOnly] = useState(false);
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
  const drawerRef = useRef<HTMLElement>(null);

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
        .select('role, ratings_reviewer')
        .eq('id', data.session.user.id)
        .maybeSingle();
      if (cancelled) return;
      setProfileError(queryError?.message ?? null);
      if (queryError) {
        setGate('error');
        return;
      }
      // 20270310 gave «الأمن» a flag of his own: a second party who approves
      // ratings without being an admin, because an admin can do everything
      // else too. The gate has to know about the flag, or the flag is a
      // permission nobody can use.
      const isAdmin = profile?.role === 'admin';
      const isReviewer = profile?.ratings_reviewer === true;
      if (!isAdmin && !isReviewer) {
        setGate('forbidden');
        return;
      }
      if (!isAdmin) {
        // No second factor and no alerts: 0047's window is about admins, and
        // every other panel call is admin-only at the database anyway.
        setReviewerOnly(true);
        setGate('ready');
        return;
      }
      setReviewerOnly(false);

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

  // ---- digits ------------------------------------------------------------
  // One setting decides whether the panel prints ١٢٣ or 123, and the app reads
  // the same row. Latin unless he has chosen Arabic; a missing row is Latin,
  // never an Arabic-Indic fallback. The state bump is what makes the numbers
  // already on screen reprint once the setting arrives.
  const [, setDigitsVersion] = useState(0);
  useEffect(() => {
    let alive = true;
    void readSetting<unknown>('number_system', 'latin').then((value) => {
      if (!alive) return;
      setNumberSystem(value);
      setDigitsVersion((n) => n + 1);
    });
    return () => {
      alive = false;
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
    // The status bar in the installed app follows the palette, so theme.css
    // stays the only file that names a colour.
    const brand = getComputedStyle(document.documentElement).getPropertyValue('--brand').trim();
    const meta = document.querySelector('meta[name="theme-color"]');
    if (brand && meta) meta.setAttribute('content', brand);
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
    setQuery('');
  }, [pathname]);

  // The drawer covers the page on a phone: lock the page behind it, and let
  // Escape close it the way every other Android sheet does.
  useEffect(() => {
    if (!mobileOpen) return undefined;
    const previous = document.body.style.overflow;
    document.body.style.overflow = 'hidden';
    drawerRef.current?.focus();
    const onKey = (event: KeyboardEvent) => {
      if (event.key === 'Escape') setMobileOpen(false);
    };
    document.addEventListener('keydown', onKey);
    return () => {
      document.body.style.overflow = previous;
      document.removeEventListener('keydown', onKey);
    };
  }, [mobileOpen]);

  // ---- live header data ---------------------------------------------------
  useEffect(() => {
    if (gate !== 'ready') return;
    const sb = getSupabase();
    if (!sb) return;
    let alive = true;
    const load = async () => {
      if (reviewerOnly) {
        // A reviewer has one number to watch: how many are waiting on him.
        const { count } = await sb
          .from('ratings')
          .select('id', { count: 'exact', head: true })
          .eq('status', 'pending');
        if (!alive) return;
        setAlerts({ ...NO_ALERTS, ratings: Number(count ?? 0) });
        return;
      }
      const [{ data: overview }, { data: state }, { data: manualOtp }, { count: pendingRatings }] =
        await Promise.all([
        sb.rpc('admin_overview'),
        sb.from('app_settings').select('value').eq('key', 'system_state').maybeSingle(),
        // Manual OTP: the requests waiting for the owner to send the code. The
        // RPC is admin-only and answers an empty list everywhere else, and a
        // project without 20270104 just errors into `null`.
        sb.rpc('admin_manual_otp_pending'),
        // Ratings waiting for a decision (20270310). Counted here rather than in
        // `admin_overview` so the badge works on a database that has the table
        // and not yet the RPC body.
        sb.from('ratings').select('id', { count: 'exact', head: true }).eq('status', 'pending'),
      ]);
      if (!alive) return;
      const row = (overview ?? {}) as Record<string, number>;
      setAlerts({
        complaints: Number(row.open_complaints ?? 0),
        docs: Number(row.pending_docs ?? 0),
        topups: Number(row.pending_topups ?? 0),
        withdrawals: Number(row.pending_withdrawals ?? 0),
        otp: Array.isArray(manualOtp) ? manualOtp.length : 0,
        ratings: Number(pendingRatings ?? 0),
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
  }, [gate, pathname, reviewerOnly]);

  // A reviewer has one page. Any other address in the panel sends him back to
  // it rather than opening an admin page his role cannot read.
  useEffect(() => {
    if (!reviewerOnly) return;
    if (pathname !== RATINGS_NAV.href) router.replace(RATINGS_NAV.href);
  }, [reviewerOnly, pathname, router]);

  useEffect(() => {
    const onKey = (event: KeyboardEvent) => {
      if ((event.ctrlKey || event.metaKey) && event.key.toLowerCase() === 'k') {
        event.preventDefault();
        if (window.innerWidth <= 980) {
          setMobileOpen(true);
          return;
        }
        searchRef.current?.focus();
      }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, []);

  const badgeCount = useCallback(
    (key?: NavBadge): number => {
      switch (key) {
        case 'codes':
          return alerts.otp;
        case 'payments':
          return alerts.topups + alerts.withdrawals;
        case 'complaints':
          return alerts.complaints;
        case 'docs':
          return alerts.docs;
        case 'ratings':
          return alerts.ratings;
        case 'notifications':
          return notificationCount;
        default:
          return 0;
      }
    },
    [alerts, notificationCount],
  );

  const alertCount = alerts.complaints + alerts.docs + alerts.topups + alerts.withdrawals + alerts.otp;
  const here = useMemo(() => pageTitle(pathname), [pathname]);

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
          <div className="brand">
            <span className="logo">🔐</span> التحقق بخطوتين
          </div>
          <p style={{ fontSize: 'var(--fs-sm)', color: 'var(--muted)', marginBottom: 12 }}>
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
          <div className="brand">
            <span className="logo">🛵</span> عمهم إدارة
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
                <div dir="ltr" style={{ marginTop: 6, fontSize: 'var(--fs-xs)', opacity: 0.85 }}>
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

  const renderBadge = (key?: NavBadge, quiet = false) => {
    const count = badgeCount(key);
    if (!key || count <= 0) return null;
    return (
      <span className={`nav-badge${quiet ? ' quiet' : ''}${key === 'codes' ? ' urgent' : ''}`}>{count}</span>
    );
  };

  return (
    <div className="shell" data-collapsed={collapsed}>
      {mobileOpen ? (
        <button
          className="shell-scrim"
          aria-label="إغلاق القائمة"
          onClick={() => setMobileOpen(false)}
        />
      ) : null}

      <aside
        className="sidebar"
        data-open={mobileOpen}
        ref={drawerRef}
        tabIndex={-1}
        aria-label="قائمة الصفحات"
      >
        <div className="sidebar-brand">
          <Link href="/" className="logo" aria-label="لوحة المعلومات">
            🛵
          </Link>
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
          {/* The page he opens many times a day, above the groups. */}
          {reviewerOnly ? null : (
          <Link
            href={PINNED.href}
            className={`nav-pin${isActive(pathname, PINNED.href) ? ' active' : ''}`}
            title={collapsed ? PINNED.label : undefined}
          >
            <span className="nav-pin-icon">
              <Icon name={PINNED.icon} size={17} />
            </span>
            {collapsed ? null : (
              <span className="nav-pin-text">
                أكواد الدخول
                <small>طلبات الدخول المستنية منك</small>
              </span>
            )}
            {renderBadge(PINNED.badge)}
          </Link>
          )}

          {(reviewerOnly ? REVIEWER_NAV : NAV).map((group) => (
            <div key={group.id} className="nav-section">
              {collapsed ? <div className="nav-divider" /> : <div className="nav-group">{group.title}</div>}
              {group.items.map((item) => {
                const active = isActive(pathname, item.href);
                const showChildren = !collapsed && item.children?.length && active;
                return (
                  <div key={item.href}>
                    <Link
                      href={item.href}
                      title={collapsed ? item.label : undefined}
                      aria-current={active ? 'page' : undefined}
                      className={`nav-link${active ? ' active' : ''}`}
                    >
                      <span className="nav-icon">
                        <Icon name={item.icon} size={17} />
                      </span>
                      {collapsed ? null : <span className="nav-text">{item.label}</span>}
                      {renderBadge(item.badge)}
                    </Link>
                    {showChildren
                      ? item.children?.map((child) => (
                          <Link
                            key={child.href}
                            href={child.href}
                            className={`nav-link nav-child${
                              pathname === child.href ? ' active' : ''
                            }`}
                          >
                            <span className="nav-icon" aria-hidden>
                              <span className="nav-child-dot" />
                            </span>
                            <span className="nav-text">{child.label}</span>
                          </Link>
                        ))
                      : null}
                  </div>
                );
              })}
            </div>
          ))}
        </nav>

        <div className="sidebar-foot">
          {collapsed ? null : (
            <div className="sidebar-search">
              <div className="searchbox">
                <Icon name="search" size={15} />
                <input
                  value={query}
                  onChange={(e) => setQuery(e.target.value)}
                  placeholder="ابحث عن صفحة…"
                  aria-label="بحث في الصفحات"
                  onKeyDown={(event) => {
                    if (event.key === 'Enter' && searchHits[0]) {
                      router.push(searchHits[0].href);
                      setQuery('');
                    }
                    if (event.key === 'Escape') setQuery('');
                  }}
                />
              </div>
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
          )}
          <button
            type="button"
            className="drawer-theme"
            data-on={theme === 'dark'}
            aria-pressed={theme === 'dark'}
            onClick={() => setTheme(theme === 'dark' ? 'light' : 'dark')}
          >
            <span>{theme === 'dark' ? 'الوضع الليلي' : 'الوضع النهاري'}</span>
            <span className="switch" aria-hidden />
          </button>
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
            aria-expanded={mobileOpen}
            onClick={() => setMobileOpen((open) => !open)}
          >
            <Icon name="panel" size={19} />
          </button>

          <span className="topbar-title">
            <strong>{here.title}</strong>
            {here.group ? <small>{here.group}</small> : null}
          </span>

          <div className="searchbox topbar-search">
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

          {reviewerOnly ? null : (
          <Link
            href="/control"
            className={`status-pill ${systemState}`}
            title="حالة التطبيق — تُضبط من مركز التحكم"
          >
            <span className="dot" />
            {systemState === 'online' ? 'التطبيق يعمل' : 'وضع الصيانة'}
          </Link>
          )}

          <div className="topbar-actions">
            {/* The codes page is one tap from every screen. */}
            {reviewerOnly ? null : (
            <Link href={PINNED.href} className="icon-btn codes" aria-label="أكواد الدخول المستنية">
              <Icon name="message" size={17} />
              <span className="codes-label">أكواد</span>
              {alerts.otp > 0 ? <span className="badge-dot">{alerts.otp}</span> : null}
            </Link>
            )}

            <div className="menu-wrap">
              <button
                type="button"
                className="icon-btn"
                aria-label="الإشعارات والتنبيهات"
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
                    { label: 'وثائق كباتن', value: alerts.docs, href: '/users' },
                    { label: 'شكاوى مفتوحة', value: alerts.complaints, href: '/complaints' },
                    { label: 'تقييمات مستنية اعتماد', value: alerts.ratings, href: '/ratings' },
                  ].map((row) => (
                    <Link key={row.label} href={row.href} className="menu-row">
                      <span>{row.label}</span>
                      <strong style={{ color: row.value > 0 ? 'var(--danger)' : 'var(--muted)' }}>
                        {row.value}
                      </strong>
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

            {/* A direction toggle is a build-time aid, not something the owner
                needs: the panel is Arabic and RTL. It stays in development and
                out of the deployed bar, where it printed two Latin letters. */}
            {process.env.NODE_ENV !== 'production' ? (
              <button
                type="button"
                className="lang-btn"
                aria-label="تبديل اتجاه الواجهة"
                onClick={() => setDir(dir === 'rtl' ? 'ltr' : 'rtl')}
              >
                {dir === 'rtl' ? 'RTL' : 'LTR'}
              </button>
            ) : null}

            <div className="menu-wrap">
              <button
                type="button"
                className="profile-btn"
                aria-expanded={openMenu === 'profile'}
                aria-label="حسابي"
                onClick={() => setOpenMenu(openMenu === 'profile' ? null : 'profile')}
              >
                <span className="avatar">{(adminEmail[0] ?? 'A').toUpperCase()}</span>
                <span className="profile-text">
                  <strong>أدمن</strong>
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
