import type { IconName } from '@/components/icons';

/**
 * One navigation tree, and the only navigation axis in the panel.
 *
 * The rule this file follows: a page appears in the sidebar once, and a page
 * that is a detail of another page hangs under it. A tab inside a page filters
 * that page; it never restates this list under a second set of names.
 *
 * Six groups, ordered by how often the owner opens them, with the codes page
 * pinned above the groups because he opens it many times a day.
 */
export type NavBadge = 'codes' | 'payments' | 'complaints' | 'notifications' | 'docs' | 'ratings';

export type NavItem = {
  href: string;
  label: string;
  icon: IconName;
  keywords?: string;
  badge?: NavBadge;
  children?: Array<Pick<NavItem, 'href' | 'label' | 'keywords'>>;
};

export type NavGroup = {
  id: string;
  title: string;
  items: NavItem[];
};

/** The page he opens many times a day: one tap from the header and the drawer. */
export const PINNED: NavItem = {
  href: '/otp',
  label: 'أكواد الدخول',
  icon: 'message',
  keywords: 'otp whatsapp codes login manual دخول كود أكواد واتساب تسجيل',
  badge: 'codes',
};

/**
 * The ratings queue, named once.
 *
 * It is the only page a `ratings_reviewer` may open: «الأمن» is a second party
 * who approves ratings without being an admin, so the panel has to give him
 * exactly this page and nothing else. That is why the item is a constant rather
 * than an entry in the list — [REVIEWER_NAV] is built from the same object the
 * admin's «الناس» group shows, so the two can never drift apart.
 */
export const RATINGS_NAV: NavItem = {
  // Every rating waits here until an admin or a named reviewer approves it. The
  // badge is the count of what is waiting: a rating is not published, does not
  // count in anyone's average, and is not readable by the person it is about
  // until someone decides.
  href: '/ratings',
  label: 'التقييمات',
  icon: 'flag',
  keywords: 'ratings reviews تقييمات مراجعة اعتماد رفض تقييم',
  badge: 'ratings',
};

/** What a reviewer who is not an admin sees: one group, one page. */
export const REVIEWER_NAV: NavGroup[] = [
  { id: 'review', title: 'المراجعة', items: [RATINGS_NAV] },
];

export const NAV: NavGroup[] = [
  {
    id: 'today',
    title: 'اليوم',
    items: [
      { href: '/', label: 'لوحة المعلومات', icon: 'grid', keywords: 'dashboard نظرة عامة رئيسية' },
      { href: '/orders', label: 'الطلبات المباشرة', icon: 'receipt', keywords: 'orders trips طلبات رحلات' },
      { href: '/emergency', label: 'طوارئ SOS', icon: 'siren', keywords: 'sos emergency طوارئ نجدة' },
      {
        // What the map promised against what the ride did (20270311). Sorted by
        // the gap, because the point of the page is to find the big ones.
        href: '/trip-actuals',
        label: 'المسافة الفعلية',
        icon: 'map',
        keywords: 'distance actual estimated trips مسافة فعلية مقدّرة رحلات فرق',
      },
      {
        // Every kitchen order whose money is stopped, sorted by how long it has
        // waited, with the four causes that release it (20270355).
        href: '/kitchen-disputes',
        label: 'طلبات محتاجة تدخل',
        icon: 'siren',
        keywords: 'disputes kitchen orders held money خلافات طلبات محتاجة تدخل فلوس موقوفة',
      },
      {
        href: '/complaints',
        label: 'الشكاوى',
        icon: 'message',
        keywords: 'complaints شكاوى رسائل رد',
        badge: 'complaints',
      },
      {
        href: '/support',
        label: 'محادثات الدعم',
        icon: 'message',
        keywords: 'support chat دعم محادثات رسائل تواصل',
      },
    ],
  },
  {
    id: 'people',
    title: 'الناس',
    items: [
      {
        href: '/users',
        label: 'المستخدمون والكباتن',
        icon: 'users',
        keywords: 'users captains riders parents docs documents gender verification مستخدمين كباتن وثائق توثيق ركاب أولياء',
        badge: 'docs',
      },
      RATINGS_NAV,
      {
        // The matrix the app reads for every role's gate: which papers, which
        // side, required or optional. Edited here instead of by migration, so a
        // change is a click rather than a deploy.
        href: '/documents/roles',
        label: 'مستندات الأدوار',
        icon: 'shield',
        keywords: 'documents roles matrix مستندات أدوار ورق مطلوب اختياري أمامي خلفي',
      },
      {
        // Which roles the picker offers. Turning one off stops offering it; it
        // does not take it from anyone who already holds it.
        href: '/settings/roles',
        label: 'الأدوار المتاحة',
        icon: 'shield',
        keywords: 'roles available settings أدوار متاحة تشغيل إيقاف',
      },
      {
        href: '/vehicles/review',
        label: 'مراجعة مركبات الكباتن',
        icon: 'box',
        keywords: 'vehicles review مركبات مراجعة اعتماد رفض كابتن مندوب توصيل',
      },
    ],
  },
  {
    // Every price in the panel lives in this group: the catalogue, the
    // commission, and the school contracts. Nothing else sets a price.
    id: 'prices',
    title: 'الخدمات والأسعار',
    items: [
      {
        href: '/services',
        label: 'الخدمات',
        icon: 'tag',
        keywords: 'services خدمات تسعير فئات مركبات vehicles scooters موتوسيكل',
      },
      { href: '/pricing', label: 'التسعير والعمولة', icon: 'wallet', keywords: 'pricing commission levels تسعير عمولة مستويات' },
      {
        // The matrix: every service type, and under it every vehicle class with
        // its own fare. A sibling of /pricing, not a child: /pricing sets the
        // service's own fare and the commission, this sets what each class pays.
        href: '/prices',
        label: 'مصفوفة الأسعار',
        icon: 'tag',
        keywords: 'prices fares vehicles matrix أسعار مركبات فئات مصفوفة ملاكي موتوسيكل',
      },
      {
        // School prices are the school's own record: one row, one price.
        // /pricing only carries the app-wide defaults and the commission.
        href: '/schools',
        label: 'المدارس',
        icon: 'users',
        keywords: 'schools مدارس أسعار اشتراك',
        children: [
          {
            href: '/schools/subscriptions',
            label: 'اشتراكات ومقاعد',
            keywords: 'subscriptions اشتراكات مقاعد',
          },
        ],
      },
      { href: '/locations', label: 'المناطق والمحافظات', icon: 'map', keywords: 'zones locations مناطق محافظات' },
    ],
  },
  {
    id: 'content',
    title: 'المحتوى',
    items: [
      {
        href: '/market',
        label: 'محلك',
        icon: 'box',
        keywords: 'market طازة ماركت',
      },
      {
        // Home food: a sibling of طازة because both are the two catalogue
        // surfaces the operator runs himself.
        href: '/kitchens',
        label: 'المطابخ البيتية',
        icon: 'box',
        keywords: 'kitchens مطابخ أكل بيتي طبخ',
        children: [
          { href: '/kitchens/orders', label: 'طلبات المطابخ', keywords: 'kitchen orders طلبات توصيل كابتن' },
          { href: '/kitchens/menu', label: 'أكل المطابخ', keywords: 'kitchen menu أكل أسعار' },
        ],
      },
      {
        // A promo code is not a طازة object: the table is not grocery-only,
        // so the name must not claim it is.
        href: '/coupons',
        label: 'الكوبونات',
        icon: 'tag',
        keywords: 'coupons كوبون خصم طازة promo',
      },
      { href: '/news', label: 'آخر الأخبار', icon: 'message', keywords: 'news أخبار منشورات' },
    ],
  },
  {
    id: 'money',
    title: 'الفلوس',
    items: [
      {
        href: '/payments',
        label: 'مدفوعات المحفظة',
        icon: 'wallet',
        keywords: 'payments topups withdrawals إيداعات سحوبات محفظة',
        badge: 'payments',
      },
      {
        // One report entry. The monthly ledger is a detail of it.
        href: '/reports',
        label: 'التقارير',
        icon: 'chart',
        keywords: 'reports تقارير تصدير csv رسوم بيانية مالي شهر',
      },
    ],
  },
  {
    id: 'setup',
    title: 'الإعدادات',
    items: [
      {
        href: '/settings',
        label: 'إعدادات التطبيق',
        icon: 'gear',
        keywords: 'settings theme payments قواعد إعدادات',
        children: [
          {
            href: '/settings/app',
            label: 'كل المفاتيح (متقدّم)',
            keywords: 'app settings keys مفاتيح متقدم',
          },
          {
            // The same keys, with what each one controls. The editing screen
            // answers "what is the value"; this one answers "what does it do".
            href: '/settings/explained',
            label: 'شرح كل إعداد',
            keywords: 'settings explained شرح إعدادات معنى',
          },
        ],
      },
      { href: '/control', label: 'مركز التحكم والإطلاق', icon: 'flag', keywords: 'feature flags launch اطلاق مزايا' },
      { href: '/security', label: 'الأمان والتحقق', icon: 'shield', keywords: 'security 2fa أمان تحقق' },
      // The one change log. /settings/history is a per-key drill-down of it,
      // reachable from the settings pages, not a second entry here.
      { href: '/audit', label: 'سجل التعديلات', icon: 'shield', keywords: 'audit تدقيق سجل تعديلات تغييرات' },
      { href: '/health', label: 'صحة الخادم', icon: 'chart', keywords: 'health خادم حالة' },
      {
        // What the program is made of: the tables, their row counts, and the
        // screen that reads each one.
        href: '/system-map',
        label: 'خريطة النظام',
        icon: 'grid',
        keywords: 'system map tables schema جداول خريطة النظام قاعدة بيانات من أين',
      },
      {
        // What is failing right now, with the database error that caused it.
        href: '/broken',
        label: 'إيه اللي مكسور',
        icon: 'siren',
        keywords: 'broken errors failures أخطاء مكسور فشل مشكلة',
      },
    ],
  },
];

const childItems = (item: NavItem) =>
  (item.children ?? []).map((child) => ({
    href: child.href,
    label: child.label,
    icon: item.icon,
    keywords: child.keywords,
  }));

/** Every page, children included: the search reads this list. */
export const ALL_NAV_ITEMS: Array<NavItem & { parent?: string }> = [
  PINNED,
  ...NAV.flatMap((group) =>
    group.items.flatMap((item) => [
      item,
      ...childItems(item).map((child) => ({ ...child, parent: item.label })),
    ]),
  ),
];

export const groupOf = (href: string): NavGroup | undefined =>
  NAV.find((group) =>
    group.items.some((item) => item.href === href || item.children?.some((c) => c.href === href)),
  );

/**
 * Which sidebar row is lit for a path.
 *
 * A few pages were merged into a workspace but kept their old routes, so the
 * parent has to claim them: /vehicles belongs to /services,
 * /levels to /pricing, and a sub-page lights its parent too.
 */
export const isActive = (pathname: string, href: string): boolean => {
  if (href === '/') return pathname === '/';
  if (href === '/services') {
    return ['/services', '/vehicles', '/vehicle-min-years'].some(
      (prefix) => pathname === prefix || pathname.startsWith(`${prefix}/`),
    );
  }
  if (href === '/pricing') {
    return ['/pricing', '/levels'].some(
      (prefix) => pathname === prefix || pathname.startsWith(`${prefix}/`),
    );
  }
  if (href === '/users') {
    return ['/users', '/captains', '/documents', '/verifications'].some(
      (prefix) => pathname === prefix || pathname.startsWith(`${prefix}/`),
    );
  }
  // /settings/history has no row of its own; it lights the settings row.
  if (href === '/settings') {
    return pathname === '/settings' || pathname.startsWith('/settings/');
  }
  // The monthly ledger is a child of the reports page.
  if (href === '/reports') {
    return pathname === '/reports' || pathname === '/finance';
  }
  return pathname === href || pathname.startsWith(`${href}/`);
};

/** The title the header shows on a phone, where the sidebar is behind a tap. */
export const pageTitle = (pathname: string): { title: string; group: string } => {
  const direct = ALL_NAV_ITEMS.find((item) => item.href === pathname);
  if (direct) return { title: direct.label, group: groupOf(direct.href)?.title ?? '' };
  const parent = NAV.flatMap((group) => group.items).find((item) => isActive(pathname, item.href));
  if (parent) return { title: parent.label, group: groupOf(parent.href)?.title ?? '' };
  return { title: 'لوحة التحكم', group: '' };
};
