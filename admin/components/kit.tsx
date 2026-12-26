'use client';

import Link from 'next/link';
import { usePathname } from 'next/navigation';
import { Icon, type IconName } from './icons';
import { useEffect, useState, type ReactNode } from 'react';

/**
 * The panel's building blocks.
 *
 * Everything here reads the classes in app/globals.css, so a page built from
 * these pieces and a page built from the plain `.card` / `<table>` markup look
 * like the same product — one spacing scale, one radius, one type scale, one
 * set of states.
 */

export const cx = (...parts: Array<string | false | null | undefined>): string =>
  parts.filter(Boolean).join(' ');

export const cardCls = 'card';
export const inputCls = 'input';
export const btnCls = 'btn';
export const ghostCls = 'btn btn-ghost';
export const dangerCls = 'btn btn-danger';
export const quietCls = 'btn btn-quiet';
export const linkBtnCls = 'btn-link';
export const tableCls = 'table';
export const thCls = '';
export const tdCls = '';

/**
 * The panel's one switch.
 *
 * On and off must be readable without comparing two rows, in sunlight, and
 * without relying on colour: the track is filled and the knob carries a check
 * when on, the track is outlined and the knob carries a dash when off, and the
 * word «مفعّلة» / «مقفولة» is printed next to it.
 */
export function Switch({
  checked,
  onChange,
  label,
  disabled,
  size = 'md',
  showState = true,
  testId,
  stateWords,
}: {
  checked: boolean;
  onChange: (next: boolean) => void;
  /** Accessible name; the visible state word is separate from it. */
  label: string;
  disabled?: boolean;
  size?: 'sm' | 'md';
  showState?: boolean;
  testId?: string;
  /**
   * The two words printed beside the track, `[on, off]`.
   *
   * Settings screens keep «مفعّلة» / «مقفولة». الخدمات says «ظاهرة» /
   * «مخفية», because there the switch is about what the app shows.
   */
  stateWords?: [string, string];
}) {
  return (
    <button
      type="button"
      role="switch"
      aria-checked={checked}
      // The name stays the label. The state is `aria-checked`, which every
      // screen reader already announces; folding it into the name made the
      // switch impossible to find by its own label, and announced it twice.
      aria-label={label}
      data-testid={testId}
      disabled={disabled}
      onClick={() => onChange(!checked)}
      className={cx('switch', checked ? 'is-on' : 'is-off', size === 'sm' && 'is-sm')}
    >
      <span className="switch-track" aria-hidden>
        {/* The knob is a knob. A tick inside a switch is a checkbox's idiom, and
            a green track with a tick reads as "saved" rather than "on". The
            state is the word beside it and `aria-checked`. */}
        <span className="switch-knob" />
      </span>
      {showState ? (
        <span className="switch-state">
          {stateWords ? stateWords[checked ? 0 : 1] : checked ? 'مفعّلة' : 'مقفولة'}
        </span>
      ) : null}
    </button>
  );
}

/** The page's own header: where he is, and the one thing he came to do. */
export function PageHeader({
  title,
  subtitle,
  actions,
  meta,
}: {
  title: string;
  subtitle?: string;
  actions?: ReactNode;
  meta?: ReactNode;
}) {
  return (
    <header className="page-head">
      <div>
        {/* The app bar carries the title; printing it again here cost ~90px on
            every screen and said the same thing twice. Kept for screen readers. */}
        <h1 className="sr-only">{title}</h1>
        {subtitle ? <p>{subtitle}</p> : null}
        {meta ? <div className="page-head-meta">{meta}</div> : null}
      </div>
      {actions ? <div className="page-head-actions">{actions}</div> : null}
    </header>
  );
}

export function Panel({
  title,
  description,
  actions,
  children,
  className,
  id,
}: {
  title?: string;
  description?: string;
  actions?: ReactNode;
  children: ReactNode;
  className?: string;
  id?: string;
}) {
  return (
    <section className={cx(cardCls, className)} id={id}>
      {title || actions ? (
        <div className="card-head">
          <div>
            {title ? <h2>{title}</h2> : null}
            {description ? <p>{description}</p> : null}
          </div>
          {actions ? <div className="card-head-actions">{actions}</div> : null}
        </div>
      ) : null}
      {children}
    </section>
  );
}

export function Field({
  label,
  hint,
  error,
  children,
  className,
}: {
  label: string;
  hint?: string;
  error?: string;
  children: ReactNode;
  className?: string;
}) {
  return (
    <label className={cx('field', className)}>
      <span>{label}</span>
      {children}
      {error ? <span style={{ color: 'var(--danger)', fontSize: 'var(--fs-xs)' }}>{error}</span> : null}
      {!error && hint ? <span style={{ color: 'var(--muted)', fontSize: 'var(--fs-2xs)' }}>{hint}</span> : null}
    </label>
  );
}

/** A labelled setting row: the words on one side, the switch on the other. */
export function Toggle({
  checked,
  onChange,
  label,
  hint,
  disabled,
  testId,
  stateWords,
}: {
  checked: boolean;
  onChange: (next: boolean) => void;
  label: string;
  hint?: string;
  disabled?: boolean;
  testId?: string;
  /** The state in words, `[on, off]`, when «مفعّلة»/«مقفولة» is not the fact. */
  stateWords?: [string, string];
}) {
  return (
    <div className="toggle-row" data-on={checked} aria-disabled={disabled || undefined}>
      <span className="toggle-text">
        <strong>{label}</strong>
        {hint ? <small>{hint}</small> : null}
      </span>
      <Switch
        checked={checked}
        onChange={onChange}
        label={label}
        disabled={disabled}
        testId={testId}
        stateWords={stateWords}
      />
    </div>
  );
}

export function Badge({
  children,
  tone = 'info',
}: {
  children: ReactNode;
  tone?: 'info' | 'ok' | 'warn' | 'danger' | 'neutral';
}) {
  return <span className={cx('badge', `badge-${tone}`)}>{children}</span>;
}

export function Skeleton({ className, width }: { className?: string; width?: number | string }) {
  return (
    <div
      className={cx('skeleton', className)}
      style={width ? { width, height: className ? undefined : 14 } : { height: className ? undefined : 14 }}
      aria-hidden
    />
  );
}

/** Three grey rows shaped like the table that is about to arrive. */
export function SkeletonTable({ rows = 5, cols = 5 }: { rows?: number; cols?: number }) {
  return (
    <div className="skeleton-table" aria-busy="true" aria-label="جارٍ التحميل" role="status">
      <div className="skeleton-row">
        {Array.from({ length: cols }).map((_, col) => (
          <Skeleton key={col} className="h-4 flex-1" />
        ))}
      </div>
      {Array.from({ length: rows }).map((_, row) => (
        <div key={row} className="skeleton-row">
          {Array.from({ length: cols }).map((__, col) => (
            <Skeleton key={col} className="h-6 flex-1" />
          ))}
        </div>
      ))}
    </div>
  );
}

export function EmptyState({
  title,
  message,
  action,
  icon = '🗂',
}: {
  title: string;
  message?: string;
  action?: ReactNode;
  icon?: string;
}) {
  return (
    <div className="state">
      <span className="state-icon" aria-hidden>
        {icon}
      </span>
      <p className="state-title">{title}</p>
      {message ? <p className="state-text">{message}</p> : null}
      {action ? <div className="state-actions">{action}</div> : null}
    </div>
  );
}

export function ErrorState({ message, onRetry }: { message: string; onRetry?: () => void }) {
  return (
    <div className="state error" role="alert">
      <span className="state-icon" aria-hidden>
        ⚠
      </span>
      <p className="state-title">تعذّر تحميل البيانات</p>
      <p className="state-text">{message}</p>
      {onRetry ? (
        <div className="state-actions">
          <button type="button" className={ghostCls} onClick={onRetry}>
            إعادة المحاولة
          </button>
        </div>
      ) : null}
    </div>
  );
}

export type TabItem = { id: string; label: string; count?: number };

export function Tabs({
  items,
  active,
  onChange,
}: {
  items: TabItem[];
  active: string;
  onChange: (id: string) => void;
}) {
  return (
    <div role="tablist" className="tabs">
      {items.map((item) => (
        <button
          key={item.id}
          role="tab"
          type="button"
          aria-selected={active === item.id}
          onClick={() => onChange(item.id)}
          className={cx('tab', active === item.id && 'is-active')}
        >
          {item.label}
          {item.count != null ? <span style={{ opacity: 0.75, marginInlineStart: 6 }}>({item.count})</span> : null}
        </button>
      ))}
    </div>
  );
}

export function Modal({
  open,
  title,
  subtitle,
  onClose,
  children,
  footer,
  width = 'max-w-2xl',
}: {
  open: boolean;
  title: string;
  /** The line under the title: who the record belongs to, and its state. */
  subtitle?: ReactNode;
  onClose: () => void;
  children: ReactNode;
  footer?: ReactNode;
  width?: string;
}) {
  useEffect(() => {
    if (!open) return undefined;
    const onKey = (event: KeyboardEvent) => {
      if (event.key === 'Escape') onClose();
    };
    document.addEventListener('keydown', onKey);
    const previous = document.body.style.overflow;
    document.body.style.overflow = 'hidden';
    return () => {
      document.removeEventListener('keydown', onKey);
      document.body.style.overflow = previous;
    };
  }, [open, onClose]);

  if (!open) return null;

  return (
    <div className="modal-scrim">
      <div className="modal-backdrop" aria-hidden onClick={onClose} />
      <div role="dialog" aria-modal="true" aria-label={title} className={cx('modal-card', width)}>
        <div className="modal-head">
          <div>
            <h2>{title}</h2>
            {subtitle ? <p className="modal-sub">{subtitle}</p> : null}
          </div>
          <button type="button" className={quietCls} onClick={onClose} aria-label="إغلاق">
            ✕
          </button>
        </div>
        <div className="modal-body">{children}</div>
        {footer ? <div className="modal-foot">{footer}</div> : null}
      </div>
    </div>
  );
}

export function Metric({ label, value, hint }: { label: string; value: ReactNode; hint?: string }) {
  return (
    <div className="kpi">
      <div className="kpi-label">{label}</div>
      <div className="kpi-value">{value}</div>
      {hint ? <div className="kpi-hint">{hint}</div> : null}
    </div>
  );
}

/** A short amber line for a control the app does not read yet. */
export function NotWired({ children }: { children: ReactNode }) {
  return <p className="not-wired">{children}</p>;
}

export function BackLink({ href, label }: { href: string; label: string }) {
  return (
    <Link href={href} className="back-link">
      ← {label}
    </Link>
  );
}

/* =====================================================================
 * Composition primitives
 *
 * The scale, the colours and the states already existed; what the screens
 * lacked was a shared *shape*. Every one of these reads a class in
 * app/globals.css (the "composition layer" at the end of that file), so a page
 * built from them and a page that hand-rolls its own card cannot drift apart
 * without the inline-style check failing.
 *
 * Rules they encode, measured on a 390px screen:
 *   - a single number is a 64px tile, never a card  → KpiTile
 *   - a list row is 64px, identity right, value and status left → ListRow
 *   - a key/value row is 52px, explanation under the name → KvRow
 *   - one section heading, with the one way out of it → SectionHead
 * ===================================================================== */

/** A section heading: what this block is, and the one way out of it. */
export function SectionHead({
  title,
  hint,
  action,
}: {
  title: string;
  hint?: string;
  action?: ReactNode;
}) {
  return (
    <div className="block-head">
      <div>
        <h2>{title}</h2>
        {hint ? <p>{hint}</p> : null}
      </div>
      {action ? <div className="block-head-actions">{action}</div> : null}
    </div>
  );
}

/** Two-up grid of compact number tiles. */
export function KpiGrid({ children }: { children: ReactNode }) {
  return <div className="metric-grid">{children}</div>;
}

/**
 * One number. 64px tall, two to a row on a phone — the replacement for the
 * 104px card that showed a single figure and swallowed the screen.
 */
export function KpiTile({
  label,
  value,
  hint,
  warn,
  href,
}: {
  label: string;
  value: ReactNode;
  hint?: string;
  /** Amber edge: this number is a thing to look at, not just a count. */
  warn?: boolean;
  href?: string;
}) {
  const body = (
    <>
      <span className="metric-label">{label}</span>
      <span className="metric-value">{value}</span>
      {hint ? <span className="metric-hint">{hint}</span> : null}
    </>
  );
  const cls = cx('metric-tile', warn && 'is-warn');
  return href ? (
    <Link href={href} className={cls}>
      {body}
    </Link>
  ) : (
    <div className={cls}>{body}</div>
  );
}

/** A white panel holding key/value rows. */
export function KvPanel({ children, className }: { children: ReactNode; className?: string }) {
  return <div className={cx('kv-panel', className)}>{children}</div>;
}

/**
 * One setting, stated as a sentence: what it is, what it does, and its value.
 * The key name is optional and always the quietest line — he reads this to
 * decide, not to look up a column.
 */
export function KvRow({
  label,
  note,
  keyName,
  value,
  unit,
  action,
}: {
  label: string;
  note?: string;
  keyName?: string;
  value: ReactNode;
  unit?: string;
  action?: ReactNode;
}) {
  return (
    <div className="kv-row">
      <span className="kv-text">
        <span className="kv-label">{label}</span>
        {note ? <span className="kv-note">{note}</span> : null}
        {keyName ? <span className="kv-key">{keyName}</span> : null}
      </span>
      <span className="kv-value">
        {value}
        {unit ? <small>{unit}</small> : null}
      </span>
      {action}
    </div>
  );
}

/** A list of records, separated by hairlines rather than by shadows. */
export function ListRows({ children, className }: { children: ReactNode; className?: string }) {
  return <div className={cx('data-rows', className)}>{children}</div>;
}

/**
 * One record in a list: identity on the reading side, money and state on the
 * other, the whole row tappable. 64px — the shape an order, a user or a ride
 * takes on a phone.
 */
export function ListRow({
  title,
  meta,
  amount,
  unit,
  status,
  href,
  onClick,
}: {
  title: ReactNode;
  meta?: ReactNode;
  amount?: ReactNode;
  unit?: string;
  status?: ReactNode;
  href?: string;
  onClick?: () => void;
}) {
  const body = (
    <>
      <span className="data-main">
        <span className="data-title">{title}</span>
        {meta ? <span className="data-meta">{meta}</span> : null}
      </span>
      <span className="data-side">
        {amount != null ? (
          <span className="data-amount">
            {amount}
            {unit ? <small>{unit}</small> : null}
          </span>
        ) : null}
        {status}
      </span>
    </>
  );
  if (href) {
    return (
      <Link href={href} className="data-row">
        {body}
      </Link>
    );
  }
  if (onClick) {
    return (
      <button type="button" className="data-row" onClick={onClick}>
        {body}
      </button>
    );
  }
  return <div className="data-row">{body}</div>;
}

export type BottomNavItem = { href: string; label: string; icon: IconName };

/**
 * The four destinations he opens every day, within thumb reach.
 *
 * Not mounted anywhere yet: whether the panel gets a bottom bar at all is his
 * call. The component and its styles are ready for the answer.
 */
export function BottomNav({ items }: { items: BottomNavItem[] }) {
  const pathname = usePathname();
  return (
    <nav className="tabbar" aria-label="التنقل السريع">
      {items.map((item) => (
        <Link
          key={item.href}
          href={item.href}
          aria-current={pathname === item.href ? 'page' : undefined}
        >
          <Icon name={item.icon} size={21} />
          <span>{item.label}</span>
        </Link>
      ))}
    </nav>
  );
}

/* --- one service is one unit -------------------------------------------- */

/**
 * One class inside one scope: its name, whether the app shows it, and the price
 * it carries on its own — or nothing, when it inherits the scope's.
 *
 * A number appears once on the screen: on the scope head when the class
 * inherits, here when it is set.
 */
export function ClassRow({
  name,
  visible,
  price,
  onEdit,
  art,
  onEditArt,
}: {
  name: string;
  visible: boolean;
  price: number | null;
  onEdit: () => void;
  /** The class's own picture from `service_art`; the box itself opens the picker. */
  art?: { image: string; icon: string };
  onEditArt?: () => void;
}) {
  return (
    <div className="class-row">
      {onEditArt ? (
        <button
          type="button"
          className="class-art"
          aria-label={`صورة ${name}`}
          onClick={onEditArt}
        >
          {art?.image ? (
            // eslint-disable-next-line @next/next/no-img-element
            <img src={art.image} alt="" />
          ) : (
            <svg viewBox="0 0 24 24" aria-hidden>
              <path d="M4 16l4-4 3 3 4-5 5 6" />
              <path d="M4 5h16v14H4z" />
            </svg>
          )}
        </button>
      ) : null}
      <div className="class-id">
        <b>{name}</b>
        <span>{visible ? 'ظاهرة في التطبيق' : 'مخفية من التطبيق'}</span>
      </div>
      <div className="class-price">
        {price === null ? (
          <>
            <span className="price-ref">سعر النطاق</span>
            <span className="tag is-inherit">يورث</span>
          </>
        ) : (
          <>
            <span className="price-set">
              {price} <small>ج.م</small>
            </span>
            <span className="tag is-set">معدّل</span>
          </>
        )}
      </div>
      <button type="button" className="class-edit" aria-label={`تعديل سعر ${name}`} onClick={onEdit}>
        <svg viewBox="0 0 24 24" aria-hidden>
          <path d="M4 20h4l10-10-4-4L4 16v4z" />
          <path d="M14 6l4 4" />
        </svg>
      </button>
    </div>
  );
}

/** One pricing scope inside a unit: its head, then its classes. */
export function ScopeBlock({
  scope,
  visibleOf,
  priceOf,
  onEditPrice,
  artOf,
  onEditArt,
  scopeArt,
  onEditScopeArt,
  defaultOpen = false,
}: {
  scope: {
    rowId: string;
    label: string;
    rowActive: boolean;
    sharedWith: string | null;
    classes: string[];
    visible: number;
    minFare: number;
  };
  visibleOf: (name: string) => boolean;
  priceOf: (name: string) => number | null;
  onEditPrice: (name: string) => void;
  /** The class's stored picture, and the button that opens it. */
  artOf?: (name: string) => { image: string; icon: string };
  onEditArt?: (name: string) => void;
  /**
   * The scope's own picture. A scope like «خارج المدينة» is a card on the rider
   * home of its own (the wide one under the grid), so it needs a picture that
   * belongs to the scope and not to one of its classes. Its row is keyed by the
   * scope code, which is what the app reads for that card.
   */
  scopeArt?: { image: string; icon: string };
  onEditScopeArt?: () => void;
  defaultOpen?: boolean;
}) {
  const [open, setOpen] = useState(defaultOpen);
  const [all, setAll] = useState(false);
  const shown = all ? scope.classes : scope.classes.slice(0, 3);
  const inheriting = scope.classes.filter((name) => priceOf(name) === null).length;

  return (
    <div className="scope-block">
      <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
      {onEditScopeArt ? (
        <button
          type="button"
          className="class-art"
          aria-label={`صورة ${scope.label}`}
          onClick={onEditScopeArt}
        >
          {scopeArt?.image ? (
            // eslint-disable-next-line @next/next/no-img-element
            <img src={scopeArt.image} alt="" />
          ) : (
            <svg viewBox="0 0 24 24" aria-hidden>
              <path d="M4 16l4-4 3 3 4-5 5 6" />
              <path d="M4 5h16v14H4z" />
            </svg>
          )}
        </button>
      ) : null}
      <button
        type="button"
        className="scope-head"
        style={{ flex: 1, minWidth: 0 }}
        aria-expanded={open}
        onClick={() => setOpen((value) => !value)}
      >
        <b>{scope.label}</b>
        {scope.sharedWith ? <span className="tag is-inherit">مشترك</span> : null}
        {!scope.rowActive ? <span className="tag is-inherit">النطاق مخفي</span> : null}
        <span className="scope-def">
          {scope.classes.length === 0 ? (
            <b className="is-warn">0 مركبة</b>
          ) : (
            <>
              {scope.visible} من {scope.classes.length} مركبة
            </>
          )}
          {' · '}
          <b>من {scope.minFare} ج.م</b>
        </span>
        <svg className="scope-chev" viewBox="0 0 24 24" aria-hidden>
          <path d="M9 6l6 6-6 6" />
        </svg>
      </button>
      </div>

      {open ? (
        <>
          {shown.map((name) => (
            <ClassRow
              key={name}
              name={name}
              visible={visibleOf(name)}
              price={priceOf(name)}
              onEdit={() => onEditPrice(name)}
              art={artOf?.(name)}
              onEditArt={onEditArt ? () => onEditArt(name) : undefined}
            />
          ))}
          {scope.classes.length === 0 ? (
            <p className="unit-hint">مفيش مركبات في النطاق ده. ضيفها من صفحة الخدمة.</p>
          ) : null}
          {!all && scope.classes.length > 3 ? (
            <button type="button" className="more-classes" onClick={() => setAll(true)}>
              كل الفئات <b>{scope.classes.length}</b>
              <svg viewBox="0 0 24 24" aria-hidden>
                <path d="M6 9l6 6 6-6" />
              </svg>
            </button>
          ) : null}
          {inheriting > 0 ? (
            <p className="unit-hint">
              {inheriting} كلهم بيورثوا سعر النطاق. أول ما تحط سعر لفئة، بتتحول لـ«معدّل».
            </p>
          ) : null}
        </>
      ) : null}
    </div>
  );
}

/**
 * One service, whole: its state and its word, its numbers, its scopes.
 *
 * The unit is the target — `.unit-veil` is a sibling anchor covering it at
 * z-index 1 — while the switch, the scope heads, the pencils and «كل الفئات»
 * sit above it at z-index 2. Nothing here calls stopPropagation: the controls
 * are not inside the link, they are on top of it.
 */
export function ServiceUnit({
  name,
  icon,
  iconName,
  active,
  busy,
  sub,
  facts,
  onToggle,
  onArt,
  art,
  href,
  children,
}: {
  name: string;
  /** The row's own emoji, when it carries one. */
  icon: string;
  /** The panel icon the row's name maps to; the letter tile is the last resort. */
  iconName?: IconName | null;
  active: boolean;
  busy?: boolean;
  sub: string;
  facts: ReactNode;
  onToggle: (next: boolean) => void;
  /** Opens the picture picker; the icon box itself is the button. */
  onArt?: () => void;
  art?: { image: string; icon: string };
  href: string;
  children?: ReactNode;
}) {
  return (
    <article className={cx('service-unit', !active && 'is-hidden')}>
      <div className="unit-head">
        {onArt ? (
          <button
            type="button"
            className="unit-icon unit-art"
            aria-label={`صورة ${name}`}
            onClick={onArt}
          >
            {art?.image ? (
              // eslint-disable-next-line @next/next/no-img-element
              <img src={art.image} alt="" />
            ) : iconName ? (
              <Icon name={iconName} size={21} />
            ) : icon.length <= 2 ? (
              icon
            ) : (
              name.trim().charAt(0)
            )}
          </button>
        ) : (
          <span className="unit-icon" aria-hidden>
            {iconName ? (
              <Icon name={iconName} size={21} />
            ) : icon.length <= 2 ? (
              icon
            ) : (
              name.trim().charAt(0)
            )}
          </span>
        )}
        <div className="unit-id">
          <div className="unit-name">
            <b>{name}</b>
            <svg viewBox="0 0 24 24" aria-hidden>
              <path d="M15 6l-6 6 6 6" />
            </svg>
          </div>
          <div className="unit-sub">{active ? sub : `${sub} · مش ظاهرة في التطبيق`}</div>
        </div>
        <Switch
          checked={active}
          onChange={onToggle}
          label={name}
          disabled={busy}
          size="sm"
          stateWords={['ظاهرة', 'مخفية']}
        />
      </div>

      <div className="unit-facts">{facts}</div>

      {children}

      <a className="unit-veil" href={href} aria-label={`فتح ${name}`} />
    </article>
  );
}
