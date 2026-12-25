/**
 * Option lists the dashboard writes back into the database.
 *
 * The first value of each list is what the Flutter app already stores today
 * (`services.category = mobility`, `pricing_model = distance`, …), so opening a
 * seeded row and saving it never reinterprets an existing value.
 */

export type Option = { value: string; label: string };

export const CATEGORY_OPTIONS: Option[] = [
  { value: 'mobility', label: 'نقل' },
  { value: 'logistics', label: 'شحن' },
  { value: 'market', label: 'تسوق' },
  { value: 'school', label: 'تعليم' },
  { value: 'health', label: 'صحة' },
  { value: 'food', label: 'أكل' },
  { value: 'other', label: 'أخرى' },
];

export const PROVIDER_OPTIONS: Option[] = [
  { value: 'captain', label: 'كابتن' },
  { value: 'store', label: 'متجر' },
  { value: 'school', label: 'مدرسة' },
  { value: 'specialist', label: 'متخصص' },
];

export const REQUESTER_OPTIONS: Option[] = [
  { value: 'rider', label: 'راكب' },
  { value: 'parent', label: 'ولي أمر' },
  { value: 'patient', label: 'مريض' },
  { value: 'student', label: 'طالب' },
];

export const PRICING_OPTIONS: Option[] = [
  { value: 'distance', label: 'لكل رحلة (حسب المسافة)' },
  { value: 'fixed', label: 'سعر ثابت' },
  { value: 'per_month', label: 'شهري' },
  { value: 'hourly', label: 'بالساعة' },
  { value: 'free', label: 'مجاني' },
];

export const labelOf = (options: Option[], value: string | null | undefined): string =>
  options.find((option) => option.value === value)?.label ?? value ?? '—';

/** Material icon names the app can render, then emojis for the picker's second half. */
export const SERVICE_ICONS: Option[] = [
  { value: 'local_taxi', label: '🚕 سيارة أجرة (Material)' },
  { value: 'local_shipping', label: '🚚 شحن (Material)' },
  { value: 'delivery_dining', label: '🛵 مندوب توصيل (Material)' },
  { value: 'shopping_basket', label: '🧺 تسوق (Material)' },
  { value: 'school', label: '🏫 مدرسة (Material)' },
  { value: 'grid_view', label: '▦ شبكة (Material)' },
  { value: 'location_city', label: '🏙 داخل المدينة (Material)' },
  { value: 'map', label: '🗺 خريطة (Material)' },
  { value: 'directions_car', label: '🚗 سيارة (Material)' },
  { value: 'two_wheeler', label: '🛵 دراجة (Material)' },
  { value: 'local_hospital', label: '🏥 مستشفى (Material)' },
  { value: 'medical_services', label: '🩺 خدمات طبية (Material)' },
  { value: 'inventory_2', label: '📦 طرود (Material)' },
  { value: 'home_repair_service', label: '🧰 صيانة (Material)' },
  { value: 'cleaning_services', label: '🧹 تنظيف (Material)' },
  { value: 'pets', label: '🐾 حيوانات (Material)' },
  { value: 'restaurant', label: '🍽 مطاعم (Material)' },
  { value: 'local_pharmacy', label: '💊 صيدلية (Material)' },
  { value: 'build', label: '🔧 أدوات (Material)' },
  { value: 'water_drop', label: '💧 مياه (Material)' },
  { value: 'bolt', label: '⚡ كهرباء (Material)' },
  { value: '🚗', label: '🚗 سيارة' },
  { value: '🚕', label: '🚕 تاكسي' },
  { value: '🚙', label: '🚙 دفع رباعي' },
  { value: '🛻', label: '🛻 بيك أب' },
  { value: '🚐', label: '🚐 فان' },
  { value: '🚚', label: '🚚 شاحنة' },
  { value: '🛵', label: '🛵 سكوتر' },
  { value: '🏍️', label: '🏍️ موتوسيكل' },
  { value: '🛺', label: '🛺 توك توك' },
  { value: '🚲', label: '🚲 دراجة' },
  { value: '📦', label: '📦 طرد' },
  { value: '📮', label: '📮 بريد' },
  { value: '🧺', label: '🧺 سلة' },
  { value: '🛒', label: '🛒 عربة تسوق' },
  { value: '🥬', label: '🥬 خضار' },
  { value: '🍞', label: '🍞 مخبوزات' },
  { value: '🥛', label: '🥛 ألبان' },
  { value: '🏫', label: '🏫 مدرسة' },
  { value: '🎒', label: '🎒 حقيبة مدرسة' },
  { value: '🧑‍🏫', label: '🧑‍🏫 مدرّس' },
  { value: '🏥', label: '🏥 مستشفى' },
  { value: '💊', label: '💊 دواء' },
  { value: '🦷', label: '🦷 أسنان' },
  { value: '👓', label: '👓 نظارات' },
  { value: '🩺', label: '🩺 كشف طبي' },
  { value: '🧰', label: '🧰 صيانة' },
  { value: '🔧', label: '🔧 سباكة' },
  { value: '🪛', label: '🪛 كهرباء' },
  { value: '🧹', label: '🧹 تنظيف' },
  { value: '🪑', label: '🪑 نقل أثاث' },
  { value: '🧳', label: '🧳 أمتعة' },
  { value: '🐶', label: '🐶 حيوانات' },
  { value: '🌿', label: '🌿 نباتات' },
  { value: '💧', label: '💧 مياه' },
  { value: '⚡', label: '⚡ كهرباء' },
  { value: '🍽️', label: '🍽️ طعام' },
  { value: '☕', label: '☕ مشروبات' },
  { value: '🎁', label: '🎁 هدايا' },
  { value: '💳', label: '💳 دفع' },
  { value: '🛠️', label: '🛠️ خدمات' },
  { value: '📱', label: '📱 إلكترونيات' },
  { value: '👕', label: '👕 ملابس' },
  { value: '🌙', label: '🌙 ليلي' },
  { value: '🚦', label: '🚦 مرور' },
  { value: '📍', label: '📍 موقع' },
  { value: '⭐', label: '⭐ مميز' },
];

export type FlagMeta = {
  key: string;
  label: string;
  description: string;
  defaultOn: boolean;
  group: string;
};

/**
 * The switches `lib/core/config/feature_flags.dart` reads at startup — every one
 * of them, and nothing else.
 *
 * `defaultOn` is the value the app runs with when the row does not exist, so it
 * has to be the value the app actually ships: a released screen is on. It used
 * to say `false` for eighteen screens the app showed anyway, which made the
 * panel a second, wrong source for the same answer.
 */
export const FEATURE_FLAGS: FlagMeta[] = [
  {
    key: 'use_new_shells',
    label: 'القوائم الأربعة الجديدة',
    description: 'يبدّل التطبيق من ستة تبويبات إلى أربعة (راكب / كابتن / ولي أمر / إدارة).',
    defaultOn: false,
    group: 'الهيكل',
  },
  {
    key: 'safety_panel_enabled',
    label: 'لوحة الأمان في حجز الرحلة',
    description: 'يُظهر لوحة الأمان (مشاركة الرحلة، SOS) أعلى شاشة الحجز. شاشة الأمان نفسها متاحة دائمًا.',
    defaultOn: true,
    group: 'الهيكل',
  },
  {
    key: 'realtime_enabled',
    label: 'البث المباشر (Realtime)',
    description: 'مفتوح افتراضيًا: عند إغلاقه يعود تطبيق الكابتن إلى التحديث كل ٣ ثوانٍ.',
    defaultOn: true,
    group: 'الهيكل',
  },
  {
    key: 'card_payments_enabled',
    label: 'الدفع بالبطاقة (فيزا / ماستركارد / ميزة)',
    description: 'يفتح البطاقات في قائمة طرق الدفع. مقفول لحد ما بوّابة الدفع تشتغل.',
    defaultOn: false,
    group: 'الهيكل',
  },
  {
    key: 'tier_logic_enabled',
    label: 'منطق الفئات (داخلي/خارجي/سفر)',
    description: 'تفعيل مضاعفات الفئة ١.٠ / ١.٤ / ٢.٨ على التسعيرة.',
    defaultOn: false,
    group: 'مرحلة ٥',
  },
  {
    key: 'payment_selector_enabled',
    label: 'اختيار طريقة الدفع',
    description: 'يُظهر قائمة طرق الدفع الجديدة قبل تأكيد الطلب.',
    defaultOn: true,
    group: 'مرحلة ٥',
  },
  {
    key: 'font_customization_enabled',
    label: 'تخصيص الخط',
    description: 'يسمح للتطبيق بقراءة font_family و font_scale من الإعدادات.',
    defaultOn: false,
    group: 'مرحلة ٥',
  },
  {
    key: 'ride_booking_enabled',
    label: 'شاشة حجز الرحلة',
    description: 'الشاشة الجديدة لحجز المشوار؛ عند الإغلاق يعود المسار للشاشة السابقة.',
    defaultOn: true,
    group: 'مرحلة ٦',
  },
  {
    key: 'ride_tracking_enabled',
    label: 'تتبّع الرحلة',
    description: 'شاشة التتبّع المباشر للرحلة.',
    defaultOn: true,
    group: 'مرحلة ٦',
  },
  {
    key: 'ride_chat_enabled',
    label: 'محادثة الرحلة',
    description: 'دردشة الراكب مع الكابتن أثناء الرحلة.',
    defaultOn: true,
    group: 'مرحلة ٦',
  },
  {
    key: 'ride_rating_enabled',
    label: 'تقييم الرحلة',
    description: 'شاشة تقييم الكابتن بعد الوصول.',
    defaultOn: true,
    group: 'مرحلة ٦',
  },
  {
    key: 'ship_booking_enabled',
    label: 'حجز الشحن',
    description: 'شاشة حجز الشحنة والطرود.',
    defaultOn: true,
    group: 'مرحلة ٧',
  },
  {
    key: 'ship_tracking_enabled',
    label: 'تتبّع الشحنة',
    description: 'شاشة تتبّع الشحنة ونقاط الفحص.',
    defaultOn: true,
    group: 'مرحلة ٧',
  },
  {
    key: 'grocery_tracking_enabled',
    label: 'تتبّع طلب طازة',
    description: 'شاشة تتبّع الطلب بعد الدفع (/grocery/order/:id).',
    defaultOn: true,
    group: 'مرحلة ٨',
  },
  {
    key: 'grocery_enabled',
    label: 'ماركت طازة',
    description: 'سلسلة التسوق: التصفح، صفحة المنتج، السلة، والدفع.',
    defaultOn: true,
    group: 'مرحلة ٨',
  },
  {
    key: 'school_parent_enabled',
    label: 'شاشات ولي الأمر',
    description: 'لوحة ولي الأمر لمقاعد المدرسة والفواتير.',
    defaultOn: true,
    group: 'مرحلة ٩',
  },
  {
    key: 'school_tracking_enabled',
    label: 'تتبّع رحلة المدرسة',
    description: 'العرض المباشر للطالب داخل رحلة المدرسة.',
    defaultOn: true,
    group: 'مرحلة ٩',
  },
  {
    key: 'school_captain_enabled',
    label: 'شاشة كابتن المدرسة',
    description: 'شاشة الكابتن لرحلات المدرسة والخطوط.',
    defaultOn: true,
    group: 'مرحلة ٩',
  },
  {
    key: 'captain_pin_enabled',
    label: 'رمز الرحلة (PIN)',
    description: 'شاشة إدخال رمز الرحلة وبوابة البدء للكابتن.',
    defaultOn: true,
    group: 'مرحلة ١٠',
  },
  {
    key: 'captain_trip_enabled',
    label: 'ملخص الأجرة للكابتن',
    description: 'إضافة بوابة الرمز وملخص الأجرة على شاشة الرحلة القائمة.',
    defaultOn: true,
    group: 'مرحلة ١٠',
  },
  {
    key: 'captain_vehicle_enabled',
    label: 'شاشة مركبة الكابتن',
    description: 'رفع صور المركبة (أمامي/خلفي/لوحة) ومراجعتها.',
    defaultOn: true,
    group: 'مرحلة ١٠',
  },
  {
    key: 'captain_stats_enabled',
    label: 'إحصائيات الكابتن',
    description: 'الأرباح، ساعات الذروة، والتقييمات.',
    defaultOn: true,
    group: 'مرحلة ١٠',
  },
  {
    key: 'captain_withdraw_enabled',
    label: 'سحب الكابتن',
    description: 'شاشة سحب الرصيد مع تحقق الحد الأدنى وبيانات البنك.',
    defaultOn: true,
    group: 'مرحلة ١٠',
  },
  {
    key: 'captain_dashboard_enabled',
    label: 'لوحة الكابتن',
    description: 'لوحة الكابتن اليومية مع مفتاح الاتصال والاختصارات.',
    defaultOn: true,
    group: 'مرحلة ١٠',
  },
];

export type PaymentMethod = {
  code: string;
  label: string;
  /** `app_settings.payment_<code>` mirror column added by 0028. */
  mirror: string;
  kind: string;
};

/** Arabic name for each payment `kind`, so a row never prints `wallet` on an Arabic screen. */
export const PAYMENT_KIND_LABELS: Record<string, string> = {
  wallet: 'محفظة إلكترونية',
  bank: 'تحويل بنكي',
  cash: 'كاش',
  card: 'بطاقة',
  loyalty: 'نقاط ولاء',
};

export const PAYMENT_METHODS: PaymentMethod[] = [
  { code: 'vodafone', label: 'فودافون كاش', mirror: 'payment_vodafone', kind: 'wallet' },
  { code: 'orange', label: 'أورنج كاش', mirror: 'payment_orange', kind: 'wallet' },
  { code: 'etisalat', label: 'اتصالات كاش', mirror: 'payment_etisalat', kind: 'wallet' },
  { code: 'we', label: 'وي كاش', mirror: 'payment_we', kind: 'wallet' },
  { code: 'instapay', label: 'إنستا باي', mirror: 'payment_instapay', kind: 'bank' },
  { code: 'fawry', label: 'فوري', mirror: 'payment_fawry', kind: 'cash' },
  { code: 'visa', label: 'فيزا', mirror: 'payment_visa', kind: 'card' },
  { code: 'mastercard', label: 'ماستركارد', mirror: 'payment_mastercard', kind: 'card' },
  { code: 'meeza', label: 'ميزة', mirror: 'payment_meeza', kind: 'card' },
  { code: 'apple', label: 'آبل باي', mirror: 'payment_apple', kind: 'card' },
  { code: 'google', label: 'جوجل باي', mirror: 'payment_google', kind: 'card' },
  { code: 'cash', label: 'كاش', mirror: 'payment_cash', kind: 'cash' },
  { code: 'wallet', label: 'محفظة عمهم', mirror: 'payment_wallet', kind: 'wallet' },
  { code: 'valu', label: 'فاليو', mirror: 'payment_valu', kind: 'loyalty' },
  { code: 'points', label: 'نقاط المكافآت', mirror: 'payment_points', kind: 'loyalty' },
];

/** Fonts bundled with the Flutter app (`lib/core/theme/fonts.dart`). */
export const FONT_FAMILIES = ['Tajawal', 'Cairo', 'Almarai'];

export const THEME_DEFAULTS: Record<string, string> = {
  primary: '#1B3A5C',
  accent: '#FF6B35',
  warning: '#F5A524',
  danger: '#E5484D',
  background: '#F5F8FB',
  surface: '#FFFFFF',
  text_primary: '#1B3A5C',
  text_secondary: '#64798B',
};

export const TIER_COLOR_DEFAULTS = {
  intra: '#FF6B35',
  inter: '#1B3A5C',
  travel: '#2D9CDB',
};

export const ADMIN_ACCENT_DEFAULT = '#FF6B35';

/** Buckets for image uploads (created by migration 0038). */
export const BUCKETS = {
  services: 'service-images',
  vehicles: 'vehicle-images',
  schools: 'school-logos',
} as const;
