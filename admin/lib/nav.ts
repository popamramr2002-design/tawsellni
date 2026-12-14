import type { IconName } from '@/components/icons';

/**
 * One navigation tree for the whole dashboard.
 *
 * The sidebar groups pages by the job the operator is doing — operations, the
 * catalogue, people, money, content, setup — instead of listing twenty links in
 * the order they were built. The top-bar search reads the same list, so a page
 * is always one keystroke away.
 */
export type NavItem = { href: string; label: string; icon: IconName; keywords?: string };

export type NavGroup = {
  id: string;
  title: string;
  icon: IconName;
  items: NavItem[];
};

export const NAV: NavGroup[] = [
  {
    id: 'control',
    title: 'مركز التحكم',
    icon: 'grid',
    items: [
      { href: '/', label: 'لوحة المعلومات', icon: 'grid', keywords: 'dashboard نظرة عامة' },
      { href: '/control', label: 'الإطلاق والإعدادات', icon: 'flag', keywords: 'feature flags scooter escoter اطلاق' },
    ],
  },
  {
    id: 'operations',
    title: 'العمليات',
    icon: 'receipt',
    items: [
      { href: '/orders', label: 'الطلبات المباشرة', icon: 'receipt', keywords: 'orders trips طلبات' },
      { href: '/emergency', label: 'طوارئ SOS', icon: 'siren', keywords: 'sos emergency طوارئ' },
      { href: '/complaints', label: 'الشكاوى والرسائل', icon: 'message', keywords: 'complaints شكاوى' },
    ],
  },
  {
    id: 'catalogue',
    title: 'الخدمات والتسعير',
    icon: 'tag',
    items: [
      { href: '/services', label: 'الخدمات', icon: 'tag', keywords: 'services خدمات' },
      { href: '/pricing', label: 'التسعير والعمولة', icon: 'wallet', keywords: 'pricing commission تسعير عمولة' },
      { href: '/vehicles', label: 'المركبات', icon: 'scooter', keywords: 'vehicles scooters مركبات' },
      { href: '/locations', label: 'المناطق والمحافظات', icon: 'map', keywords: 'zones locations مناطق' },
      { href: '/coupons', label: 'كوبونات الخصم', icon: 'tag', keywords: 'coupons كوبون' },
      { href: '/service-art', label: 'صور الخدمات', icon: 'image', keywords: 'art images صور' },
    ],
  },
  {
    id: 'people',
    title: 'المستخدمون والكباتن',
    icon: 'users',
    items: [
      { href: '/users', label: 'المستخدمون', icon: 'users', keywords: 'users مستخدمين' },
      { href: '/captains', label: 'الكباتن والمستويات', icon: 'shield', keywords: 'captains مستويات' },
      { href: '/documents', label: 'مراجعة الوثائق', icon: 'receipt', keywords: 'documents وثائق' },
      { href: '/levels', label: 'المستويات والعمولة', icon: 'chart', keywords: 'levels tiers' },
    ],
  },
  {
    id: 'money',
    title: 'المال والتقارير',
    icon: 'wallet',
    items: [
      { href: '/payments', label: 'مدفوعات المحفظة', icon: 'wallet', keywords: 'payments topups withdrawals' },
      { href: '/finance', label: 'التقارير المالية', icon: 'chart', keywords: 'finance مالي' },
      { href: '/reports', label: 'تقارير المنصة', icon: 'chart', keywords: 'reports تقارير' },
    ],
  },
  {
    id: 'content',
    title: 'المحتوى والمدارس',
    icon: 'message',
    items: [
      { href: '/schools', label: 'المدارس والأسعار', icon: 'box', keywords: 'schools مدارس' },
      { href: '/schools/subscriptions', label: 'اشتراكات ومقاعد', icon: 'users', keywords: 'subscriptions اشتراكات' },
      { href: '/market', label: 'ماركت طازة', icon: 'box', keywords: 'market طازة' },
      { href: '/market-zones', label: 'مناطق طازة', icon: 'map', keywords: 'market zones' },
      { href: '/news', label: 'آخر الأخبار', icon: 'message', keywords: 'news أخبار' },
    ],
  },
  {
    id: 'setup',
    title: 'الإعدادات',
    icon: 'gear',
    items: [
      { href: '/settings', label: 'إعدادات التطبيق', icon: 'gear', keywords: 'settings theme payments' },
      { href: '/security', label: 'الأمان والتحقق', icon: 'shield', keywords: 'security 2fa أمان' },
    ],
  },
];

export const ALL_NAV_ITEMS: NavItem[] = NAV.flatMap((group) => group.items);

export const groupOf = (href: string): NavGroup | undefined =>
  NAV.find((group) => group.items.some((item) => item.href === href));

export const isActive = (pathname: string, href: string): boolean =>
  href === '/' ? pathname === '/' : pathname === href || pathname.startsWith(`${href}/`);
