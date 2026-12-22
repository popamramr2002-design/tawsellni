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
    id: 'operations',
    title: 'العمليات',
    icon: 'grid',
    items: [
      { href: '/', label: 'لوحة المعلومات', icon: 'grid', keywords: 'dashboard نظرة عامة' },
      { href: '/orders', label: 'الطلبات المباشرة', icon: 'receipt', keywords: 'orders trips طلبات' },
      { href: '/emergency', label: 'طوارئ SOS', icon: 'siren', keywords: 'sos emergency طوارئ' },
      { href: '/complaints', label: 'الشكاوى والرسائل', icon: 'message', keywords: 'complaints شكاوى' },
      { href: '/notifications', label: 'الإشعارات', icon: 'bell', keywords: 'notifications إشعارات unread' },
      { href: '/health', label: 'صحة الخادم', icon: 'shield', keywords: 'health خادم حالة' },
      { href: '/audit', label: 'سجل التدقيق', icon: 'shield', keywords: 'audit تدقيق سجل تعديلات' },
    ],
  },
  {
    id: 'catalogue',
    title: 'الخدمات والتسعير',
    icon: 'tag',
    items: [
      {
        href: '/services',
        label: 'الخدمات',
        icon: 'tag',
        keywords: 'services خدمات تسعير فئات مركبات vehicles scooters موتوسيكل صور service art',
      },
      {
        href: '/pricing',
        label: 'التسعير والعمولة',
        icon: 'wallet',
        keywords: 'pricing commission levels تسعير عمولة مستويات',
      },
      { href: '/coupons', label: 'كوبونات الخصم', icon: 'tag', keywords: 'coupons كوبون' },
    ],
  },
  {
    id: 'people',
    title: 'المستخدمون والكباتن',
    icon: 'users',
    items: [
      {
        href: '/users',
        label: 'المستخدمون والكباتن',
        icon: 'users',
        keywords: 'users captains riders parents docs documents gender verification مستخدمين كباتن وثائق توثيق جنس ركاب أولياء',
      },
      {
        href: '/otp',
        label: 'أكواد الدخول',
        icon: 'message',
        keywords: 'otp whatsapp codes login manual دخول كود أكواد واتساب تسجيل',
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
    title: 'المحتوى والمناطق',
    icon: 'map',
    items: [
      { href: '/schools', label: 'المدارس والأسعار', icon: 'box', keywords: 'schools مدارس' },
      { href: '/schools/subscriptions', label: 'اشتراكات ومقاعد', icon: 'users', keywords: 'subscriptions اشتراكات' },
      { href: '/market', label: 'ماركت طازة', icon: 'box', keywords: 'market طازة' },
      { href: '/market-zones', label: 'مناطق طازة', icon: 'map', keywords: 'market zones' },
      { href: '/locations', label: 'المناطق والمحافظات', icon: 'map', keywords: 'zones locations مناطق' },
      { href: '/news', label: 'آخر الأخبار', icon: 'message', keywords: 'news أخبار' },
    ],
  },
  {
    id: 'setup',
    title: 'الإعدادات',
    icon: 'gear',
    items: [
      { href: '/settings', label: 'إعدادات التطبيق', icon: 'gear', keywords: 'settings theme payments' },
      { href: '/control', label: 'مركز التحكم والإطلاق', icon: 'flag', keywords: 'feature flags launch اطلاق' },
      { href: '/security', label: 'الأمان والتحقق', icon: 'shield', keywords: 'security 2fa أمان' },
    ],
  },
];

export const ALL_NAV_ITEMS: NavItem[] = NAV.flatMap((group) => group.items);

export const groupOf = (href: string): NavGroup | undefined =>
  NAV.find((group) => group.items.some((item) => item.href === href));

export const isActive = (pathname: string, href: string): boolean => {
  if (href === '/') return pathname === '/';
  // Pages merged into a workspace keep their parent entry highlighted.
  if (href === '/services') {
    return ['/services', '/vehicles', '/service-art', '/vehicle-min-years'].some(
      (prefix) => pathname === prefix || pathname.startsWith(`${prefix}/`),
    );
  }
  if (href === '/pricing') {
    return ['/pricing', '/levels'].some(
      (prefix) => pathname === prefix || pathname.startsWith(`${prefix}/`),
    );
  }
  return pathname === href || pathname.startsWith(`${href}/`);
};
