/**
 * كل إعداد: هل رقمه شغّال، ولا مكتوب لخدمة لسه ما نزلتش.
 *
 * مصدره تدقيق 25 ديسمبر على الإنتاج وعلى شجرة `lib/` (docs/settings-audit-2026-12-25.md):
 * المفتاح اتفتّش بنصه في كل جسم دالة وview وpolicy وtrigger في `pg_proc`، وبنصه وباسم
 * المتغير في Dart، وبعدين اتسأل: الدالة اللي بتقراه بينداها حاجة؟ (cron، مشغّل، أو
 * `rpc` من التطبيق أو اللوحة).
 *
 * `pending` مش معناها إن الإعداد غلط — معناها إن الرقم محفوظ ومحدش بيقراه لسه. القيمة
 * بتفضل قابلة للتعديل، والشاشة بتقول إن التعديل مش بيتطبق دلوقتي.
 *
 * قاعدة السطر: لو حد قال معنى الرقم، اكتب المعنى — «الرقم ده هو عدد رحلات الكابتن
 * اللي بعده يتفعّل التأمين» — مش «غير مستخدم». السطر اللي بيقول الرقم لإيه أحسن من
 * عشرة بيقولوا إنه مش موصول. ولو مفيش حد قال المعنى، اكتب النتيجة العامة.
 *
 * ⚠️ الملف ده صورة من ليلة ٢٥ ديسمبر. أول ما خدمة تتنزل وتقرا مفتاح من دول — التأمين،
 * السحب، الدفع المسبق، الذروة — المفتاح بيتنقل لـ`wired: true` في نفس التغيير اللي
 * وصّله. لو ما اتنقلش، اللوحة تبقى بتقول «لسه مش موصول» عن حاجة شغّالة، وده كدب في
 * الاتجاه التاني.
 */
export type SettingWiring = {
  /** true لما يكون فيه قارئ بيوصل للقيمة فعلاً. */
  wired: boolean;
  /** لما مش موصول: بيتطبق إمتى، أو مين بيقرا الرقم الحقيقي. */
  pending?: string;
};

export const SETTING_WIRING: Record<string, SettingWiring> = {
  cancel_fee: { wired: false, pending: 'بيتطبق لما رسوم الإلغاء تتحسب في مسار الإلغاء.' },
  free_cancel_minutes: { wired: false, pending: 'بيتطبق لما مدة الإلغاء المجاني تتحسب في مسار الإلغاء.' },
  captain_alert_nudge_minutes: { wired: true },
  captain_alert_repeat_seconds: { wired: true },
  captain_cash_block_balance: { wired: false, pending: 'بيتطبق لما تحصيل كاش المطابخ من الكابتن يشتغل من التطبيق.' },
  captain_cash_in_hand_cap: { wired: true },
  captain_cash_settle_hour: { wired: true },
  captain_cash_warning_balance: { wired: false, pending: 'بيتطبق لما تحصيل كاش المطابخ من الكابتن يشتغل من التطبيق.' },
  captain_dashboard_enabled: { wired: true },
  captain_min_wallet_balance: { wired: true },
  captain_pin_enabled: { wired: true },
  captain_ready_minutes_before: { wired: false, pending: 'بيتطبق لما تنبيه الكابتن قبل الجاهزية يتفعّل.' },
  captain_stats_enabled: { wired: true },
  captain_trip_enabled: { wired: true },
  captain_vehicle_enabled: { wired: true },
  captain_withdraw_enabled: { wired: true },
  min_rating_to_receive: { wired: false, pending: 'بيتطبق لما التوزيع يفلتر بتقييم الكابتن.' },
  commission_craftsman: { wired: false, pending: 'بيتطبق لما عمولة الحرفي تتحسب من الإعداد ده. العمولة الشغّالة دلوقتي هي عمولة المشاوير.' },
  commission_delivery: { wired: false, pending: 'بيتطبق لما عمولة التوصيل تتحسب من الإعداد ده. العمولة الشغّالة دلوقتي هي عمولة المشاوير.' },
  commission_food: { wired: false, pending: 'مش بيتقرا: عمولة المطبخ بتتقرا من عمود المطبخ نفسه (kitchens.commission_pct)، وده اللي بيتخصم فعلاً.' },
  commission_rides: { wired: true },
  commission_tutoring: { wired: false, pending: 'بيتطبق لما عمولة الدروس تتحسب من الإعداد ده. العمولة الشغّالة دلوقتي هي عمولة المشاوير.' },
  captain_location_validity_seconds: { wired: false, pending: 'بيتطبق لما التطبيق يقرا القيمة دي لتحديد إن موقع الكابتن قديم.' },
  max_dispatch_distance_km: { wired: false, pending: 'بيتطبق لما التوزيع يفلتر بالمسافة.' },
  offer_countdown_seconds: { wired: false, pending: 'بيتطبق لما التوزيع التلقائي يعدّ بالثواني دي. التوزيع دلوقتي بيشتغل بمدة تانية.' },
  redistribution_count: { wired: false, pending: 'بيتطبق لما إعادة التوزيع التلقائي تشتغل.' },
  request_expiry_minutes: { wired: true },
  request_expiry_sweep_minutes: { wired: true },
  ship_booking_enabled: { wired: true },
  ship_tracking_enabled: { wired: true },
  shipment_auto_assign_deadline_minutes: { wired: false, pending: 'بيتطبق لما الإسناد التلقائي للشحنة يقرا الإعداد. التطبيق شايل ٥ دقايق جواه دلوقتي.' },
  shipment_payment_grace_minutes: { wired: false, pending: 'بيتطبق لما مهلة دفع الشحنة تتقرا من الإعداد ده في المسار الشغّال.' },
  shipment_platform_fee_percent: { wired: false, pending: 'بيتطبق لما عمولة الشحن تتحسب من الإعداد ده في المسار الشغّال.' },
  food_delivery_minutes: { wired: false, pending: 'بيتطبق لما وقت توصيل الأكل يظهر للعميل من الإعداد ده.' },
  grocery_enabled: { wired: true },
  grocery_tracking_enabled: { wired: true },
  kitchen_deposit_max: { wired: true },
  kitchen_deposit_min: { wired: true },
  kitchen_deposit_percent: { wired: true },
  kitchen_dispatch_hook_url: { wired: true },
  kitchen_dispatch_timeout_minutes: { wired: true },
  kitchen_health_certificate_days: { wired: true },
  kitchen_payment_percentages: { wired: false, pending: 'بيتطبق لما دفعات المطبخ تتقرا من الإعداد ده في المسار الشغّال.' },
  kitchen_prep_default_minutes: { wired: true },
  booking_rules: { wired: true },
  font_customization_enabled: { wired: true },
  general: { wired: true },
  launch_phase: { wired: false, pending: 'محفوظ للتاريخ؛ الإظهار بيتحكم فيه من صفحة الخدمات.' },
  market_zones: { wired: true },
  notifications: { wired: true },
  number_system: { wired: true },
  realtime_enabled: { wired: true },
  request_expiry_last_sweep_at: { wired: true },
  safety_panel_enabled: { wired: true },
  service_art: { wired: true },
  system_state: { wired: false, pending: 'مش بيتقرا: التطبيق مش بيقرا الحالة دي، فاختيار «صيانة» مش بيوقف التطبيق.' },
  theme: { wired: true },
  tier_logic_enabled: { wired: true },
  use_new_shells: { wired: true },
  vehicle_details: { wired: true },
  vehicle_min_years: { wired: true },
  vehicle_options: { wired: true },
  // He explained this one himself on 25 Dec: the number is the trip count after
  // which insurance turns on. The value is not written into the sentence — he
  // can change 50 tomorrow, and a line that says «بعد ٥٠ رحلة» would then be
  // wrong on the row that shows 60.
  insurance_min_trips: { wired: false, pending: 'بيتطبق لما التأمين يتفعّل: الرقم ده هو عدد رحلات الكابتن اللي بعده يتفعّل التأمين.' },
  insurance_paid_by: { wired: false, pending: 'بيتطبق لما التأمين على المشاوير يتفعّل: بيقول مين اللي بيدفع قيمته.' },
  insurance_required: { wired: false, pending: 'بيتطبق لما التأمين على المشاوير يتفعّل: المفتاح ده هو اللي بيقرر إذا كان التأمين إلزامي.' },
  card_payments_enabled: { wired: true },
  payment_mode_craftsman: { wired: false, pending: 'بيتطبق لما الدفع المسبق للخدمة دي يتفعّل.' },
  payment_mode_delivery: { wired: false, pending: 'بيتطبق لما الدفع المسبق للخدمة دي يتفعّل.' },
  payment_mode_food: { wired: false, pending: 'بيتطبق لما الدفع المسبق للخدمة دي يتفعّل.' },
  payment_mode_rides: { wired: false, pending: 'بيتطبق لما الدفع المسبق للخدمة دي يتفعّل.' },
  payment_mode_tutoring: { wired: false, pending: 'بيتطبق لما الدفع المسبق للخدمة دي يتفعّل.' },
  payment_selector_enabled: { wired: true },
  payments: { wired: true },
  base_fare: { wired: true },
  delivery_max_km: { wired: true },
  delivery_pricing: { wired: true },
  min_fare: { wired: true },
  negotiation_enabled: { wired: true },
  negotiation_max_percent: { wired: true },
  negotiation_min_percent: { wired: true },
  peak_end_hour: { wired: false, pending: 'بيتطبق لما سعر الذروة يتحسب من الإعداد ده.' },
  peak_multiplier: { wired: false, pending: 'بيتطبق لما سعر الذروة يتحسب من الإعداد ده. التسعير دلوقتي بيقرا قواعد التسعير.' },
  peak_start_hour: { wired: false, pending: 'بيتطبق لما سعر الذروة يتحسب من الإعداد ده.' },
  price_per_km: { wired: true },
  price_per_min: { wired: false, pending: 'بيتطبق لما سعر الدقيقة يتحسب من الإعداد ده. السعر الشغّال بيقرا سعر الدقيقة من صف الخدمة.' },
  service_fees: { wired: true },
  vehicle_class_multiplier: { wired: false, pending: 'بيتطبق لما فرق سعر فئة المركبة يتحسب من الإعداد ده.' },
  refund_policy_no_show: { wired: false, pending: 'بيتطبق لما سياسة عدم الحضور تتفعّل.' },
  manual_otp_enabled: { wired: true },
  ride_booking_enabled: { wired: true },
  ride_chat_enabled: { wired: true },
  ride_rating_enabled: { wired: true },
  ride_tracking_enabled: { wired: true },
  wait_at_door_minutes: { wired: false, pending: 'بيتطبق لما وقت الانتظار عند الباب يتحسب في الرحلة.' },
  default_lessons: { wired: false, pending: 'بيتطبق لما حجز الدروس يقرا العدد الافتراضي من الإعداد ده.' },
  school_captain_enabled: { wired: true },
  school_parent_enabled: { wired: true },
  school_tracking_enabled: { wired: true },
  max_withdrawal_daily: { wired: false, pending: 'بيتطبق لما السحب يتبعت للسيرفر. مفيش شاشة سحب في التطبيق بتنده دالة السحب دلوقتي.' },
  min_withdrawal: { wired: true },
  payout_delay_days: { wired: false, pending: 'بيتطبق لما صرف المستحقات يتحسب من الإعداد ده.' },
  ride_zones: { wired: true },
};

export function wiringOf(key: string): SettingWiring {
  return SETTING_WIRING[key] ?? { wired: true };
}
