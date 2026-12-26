/**
 * تبويبات الإعدادات: كل إعداد في تبويب واحد، ومفيش إعداد في اتنين.
 *
 * هو طلب التجميع بنفسه: «يتم تجميع كل العمليات المشتركة فى تبويبات». التقسيم
 * مكتوب هنا كمفاتيح صريحة، مش مشتق من `category`، لأن التصنيف في القاعدة بيخلط
 * حاجات مختلفة: `dispatch` فيه الشحن والرحلات مع بعض، و`general` فيه المظهر
 * والمركبات والمناطق.
 *
 * `scripts/verify-settings-tabs.mjs` بيفشل لو مفتاح ظهر في تبويبين، أو في ولا
 * تبويب — عشان مفيش إعداد يختفي في «أخرى».
 */
export type SettingsTab = {
  id: string;
  label: string;
  /** المفاتيح اللي بتظهر في التبويب، بالترتيب. */
  keys: string[];
};

export const SETTINGS_TABS: SettingsTab[] = [
  {
    id: 'general',
    label: 'عام',
    keys: [
      'general',
      'number_system',
      'theme',
      'launch_phase',
      'system_state',
      'booking_rules',
      'realtime_enabled',
      'font_customization_enabled',
      'tier_logic_enabled',
      'use_new_shells',
      'service_art',
      'vehicle_details',
      'vehicle_options',
      'vehicle_min_years',
    ],
  },
  {
    id: 'pricing',
    label: 'التسعير',
    keys: [
      'commission_rides',
      'commission_delivery',
      'commission_craftsman',
      'commission_food',
      'commission_tutoring',
      'base_fare',
      'min_fare',
      'price_per_km',
      'price_per_min',
      'peak_multiplier',
      'peak_start_hour',
      'peak_end_hour',
      'vehicle_class_multiplier',
      'service_fees',
      'negotiation_enabled',
      'negotiation_min_percent',
      'negotiation_max_percent',
    ],
  },
  {
    id: 'payments',
    label: 'المدفوعات',
    keys: [
      'payments',
      'card_payments_enabled',
      'payment_selector_enabled',
      'payment_mode_rides',
      'payment_mode_delivery',
      'payment_mode_food',
      'payment_mode_craftsman',
      'payment_mode_tutoring',
      'deposit_pct',
      'deposit_min',
      'deposit_max',
      'min_withdrawal',
      'max_withdrawal_daily',
      'payout_delay_days',
      'refund_policy_no_show',
    ],
  },
  {
    id: 'trips',
    label: 'الرحلات',
    keys: [
      'ride_booking_enabled',
      'ride_chat_enabled',
      'ride_rating_enabled',
      'ratings_window_trips',
      'order_moderation_reason_min_chars',
      'order_abuse_words',
      'ride_tracking_enabled',
      'wait_at_door_minutes',
      'request_expiry_minutes',
      'request_expiry_sweep_minutes',
      'request_expiry_last_sweep_at',
      'offer_countdown_seconds',
      'redistribution_count',
      'max_dispatch_distance_km',
      'captain_location_validity_seconds',
      'cancel_fee',
      'free_cancel_minutes',
      'ride_zones',
      'delivery_photo_required',
      'delivery_code_required',
    ],
  },
  {
    id: 'shipping',
    label: 'الشحن',
    keys: [
      'ship_booking_enabled',
      'ship_tracking_enabled',
      'shipment_auto_assign_deadline_minutes',
      'shipment_payment_grace_minutes',
      'shipment_platform_fee_percent',
    ],
  },
  {
    id: 'kitchen',
    label: 'المطبخ',
    keys: [
      'food_delivery_minutes',
      'kitchen_deposit_percent',
      'kitchen_deposit_min',
      'kitchen_deposit_max',
      'kitchen_dispatch_hook_url',
      'kitchen_dispatch_timeout_minutes',
      'kitchen_health_certificate_days',
      'kitchen_payment_percentages',
      'kitchen_prep_default_minutes',
    ],
  },
  {
    id: 'market',
    label: 'المحلات',
    keys: [
      'grocery_enabled',
      'grocery_tracking_enabled',
      'delivery_pricing',
      'delivery_max_km',
      'market_zones',
    ],
  },
  {
    id: 'captain',
    label: 'الكابتن',
    keys: [
      'captain_alert_nudge_minutes',
      'captain_alert_repeat_seconds',
      'captain_cash_block_balance',
      'captain_cash_in_hand_cap',
      'captain_cash_settle_hour',
      'captain_cash_warning_balance',
      'captain_dashboard_enabled',
      'captain_min_wallet_balance',
      'captain_pin_enabled',
      'captain_ready_minutes_before',
      'captain_stats_enabled',
      'captain_trip_enabled',
      'captain_vehicle_enabled',
      'captain_withdraw_enabled',
      'min_rating_to_receive',
    ],
  },
  {
    id: 'insurance',
    label: 'التأمين',
    keys: [
      'insurance_min_trips',
      'insurance_monthly_min_trips',
      'insurance_paid_by',
      'insurance_required',
    ],
  },
  {
    id: 'notifications',
    label: 'الإشعارات',
    keys: [
      'notifications',
    ],
  },
  {
    id: 'security',
    label: 'الأمان',
    keys: [
      'manual_otp_enabled',
      'otp_code_length',
      'safety_panel_enabled',
    ],
  },
  {
    id: 'tutoring',
    label: 'الدروس',
    keys: [
      'default_lessons',
      'school_captain_enabled',
      'school_parent_enabled',
      'school_tracking_enabled',
    ],
  },
];

export function tabOf(key: string): SettingsTab | undefined {
  return SETTINGS_TABS.find((tab) => tab.keys.includes(key));
}
