import '../../core/utils/json_utils.dart';

class AppSettings {
  const AppSettings({
    this.commissionDelivery = 12,
    this.commissionRides = fallbackCommissionRides,
    this.commissionCraftsman = 8,
    this.commissionTutoring = 10,
    this.commissionFood = 15,
    this.baseFare = 1000,
    this.pricePerKm = 500,
    this.pricePerMin = 100,
    this.minFare = 2000,
    this.peakMultiplier = 1.25,
    this.peakStartHour = 7,
    this.peakEndHour = 10,
    this.vehicleClassMultiplier = 1,
    this.freeCancelMinutes = 5,
    this.cancelFee = 0,
    this.minWithdrawal = 200,
    this.maxWithdrawalDaily = 5000,
    this.offerCountdownSeconds = 25,
    this.redistributionCount = 3,
    this.maxDispatchDistanceKm = 10,
    this.captainLocationValiditySeconds = 60,
    this.minRatingToReceive = 4,
    this.insuranceRequired = false,
    this.insuranceMinTrips = 50,
    this.insurancePaidBy = 'platform',
    this.depositPct = 20,
    this.depositMin = 5000,
    this.depositMax = 50000,
    this.foodDeliveryMinutes = 45,
    this.defaultLessons = 1,
    this.captainReadyMinutesBefore = 15,
    this.waitAtDoorMinutes = 5,
    this.payoutDelayDays = 7,
    this.refundPolicyNoShow = 'credit',
    this.paymentModeDelivery = 'full',
    this.paymentModeRides = 'full',
    this.paymentModeCraftsman = 'full',
    this.paymentModeTutoring = 'full',
    this.paymentModeFood = 'full',
    this.captainMinWalletBalance = fallbackCaptainMinWalletBalance,
    this.captainAlertRepeatSeconds = 10,
    this.captainAlertNudgeMinutes = 2,
  });

  /// The value the app uses when the admin has never saved
  /// `commission_rides`. It must equal the seed in migration 20270103, and the
  /// same row is what `company_commission_rate()` charges in the database, so
  /// the app and the server can never disagree once the row exists.
  static const double fallbackCommissionRides = 10;

  /// The wallet floor the panel seeds at -200. At or below it a captain may not
  /// go online, and the switch says so before he taps instead of the first
  /// request refusing him. Read from `app_settings.captain_min_wallet_balance`.
  static const double fallbackCaptainMinWalletBalance = -200;

  final double commissionDelivery;
  final double commissionRides;
  final double commissionCraftsman;
  final double commissionTutoring;
  final double commissionFood;
  final double baseFare;
  final double pricePerKm;
  final double pricePerMin;
  final double minFare;
  final double peakMultiplier;
  final int peakStartHour;
  final int peakEndHour;
  final double vehicleClassMultiplier;
  final int freeCancelMinutes;
  final double cancelFee;
  final double minWithdrawal;
  final double maxWithdrawalDaily;
  final int offerCountdownSeconds;
  final int redistributionCount;
  final double maxDispatchDistanceKm;
  final int captainLocationValiditySeconds;
  final double minRatingToReceive;
  final bool insuranceRequired;
  final int insuranceMinTrips;
  final String insurancePaidBy;
  final double depositPct;
  final double depositMin;
  final double depositMax;
  final int foodDeliveryMinutes;
  final int defaultLessons;
  final int captainReadyMinutesBefore;
  final int waitAtDoorMinutes;
  final int payoutDelayDays;
  final String refundPolicyNoShow;
  final String paymentModeDelivery;
  final String paymentModeRides;
  final String paymentModeCraftsman;
  final String paymentModeTutoring;
  final String paymentModeFood;

  /// Below this balance the captain cannot go online (`captain_min_wallet_balance`).
  final double captainMinWalletBalance;

  /// How often an unanswered request re-alerts a captain who is online
  /// (`captain_alert_repeat_seconds`). Ten seconds is the cadence he asked for.
  final int captainAlertRepeatSeconds;

  /// After this long with nobody accepting, the customer is nudged to raise the
  /// price (`captain_alert_nudge_minutes`). Two minutes is what he asked for.
  final int captainAlertNudgeMinutes;

  static const AppSettings defaults = AppSettings();

  static AppSettings fromRows(List<Map<String, dynamic>> rows) {
    final Map<String, dynamic> flat = <String, dynamic>{};
    for (final Map<String, dynamic> r in rows) {
      final String key = Json.str(r['key']);
      dynamic v = r['value'];
      if (v is Map && v.containsKey('value')) v = v['value'];
      flat[key] = v;
    }
    return fromFlat(flat);
  }

  static AppSettings fromFlat(Map<String, dynamic> flat) {
    double n(String key, double fallback) {
      final dynamic v = flat[key];
      if (v is num) return v.toDouble();
      if (v is String) return double.tryParse(v) ?? fallback;
      return fallback;
    }

    bool b(String key, bool fallback) {
      final dynamic v = flat[key];
      if (v is bool) return v;
      if (v is String) return v == 'true';
      if (v is num) return v != 0;
      return fallback;
    }

    String s(String key, String fallback) {
      final dynamic v = flat[key];
      if (v is String) return v;
      if (v != null) return v.toString();
      return fallback;
    }

    int i(String key, int fallback) => n(key, fallback.toDouble()).round();

    return AppSettings(
      commissionDelivery: n('commission_delivery', 12),
      commissionRides: n('commission_rides', fallbackCommissionRides),
      commissionCraftsman: n('commission_craftsman', 8),
      commissionTutoring: n('commission_tutoring', 10),
      commissionFood: n('commission_food', 15),
      baseFare: n('base_fare', 1000),
      pricePerKm: n('price_per_km', 500),
      pricePerMin: n('price_per_min', 100),
      minFare: n('min_fare', 2000),
      peakMultiplier: n('peak_multiplier', 1.25),
      peakStartHour: i('peak_start_hour', 7),
      peakEndHour: i('peak_end_hour', 10),
      vehicleClassMultiplier: n('vehicle_class_multiplier', 1),
      freeCancelMinutes: i('free_cancel_minutes', 5),
      cancelFee: n('cancel_fee', 0),
      minWithdrawal: n('min_withdrawal', 200),
      maxWithdrawalDaily: n('max_withdrawal_daily', 5000),
      offerCountdownSeconds: i('offer_countdown_seconds', 25),
      redistributionCount: i('redistribution_count', 3),
      maxDispatchDistanceKm: n('max_dispatch_distance_km', 10),
      captainLocationValiditySeconds: i('captain_location_validity_seconds', 60),
      minRatingToReceive: n('min_rating_to_receive', 4),
      insuranceRequired: b('insurance_required', false),
      insuranceMinTrips: i('insurance_min_trips', 50),
      insurancePaidBy: s('insurance_paid_by', 'platform'),
      depositPct: n('deposit_pct', 20),
      depositMin: n('deposit_min', 5000),
      depositMax: n('deposit_max', 50000),
      foodDeliveryMinutes: i('food_delivery_minutes', 45),
      defaultLessons: i('default_lessons', 1),
      captainReadyMinutesBefore: i('captain_ready_minutes_before', 15),
      waitAtDoorMinutes: i('wait_at_door_minutes', 5),
      payoutDelayDays: i('payout_delay_days', 7),
      refundPolicyNoShow: s('refund_policy_no_show', 'credit'),
      paymentModeDelivery: s('payment_mode_delivery', 'full'),
      paymentModeRides: s('payment_mode_rides', 'full'),
      paymentModeCraftsman: s('payment_mode_craftsman', 'full'),
      paymentModeTutoring: s('payment_mode_tutoring', 'full'),
      paymentModeFood: s('payment_mode_food', 'full'),
      captainMinWalletBalance:
          n('captain_min_wallet_balance', fallbackCaptainMinWalletBalance),
      captainAlertRepeatSeconds: i('captain_alert_repeat_seconds', 10),
      captainAlertNudgeMinutes: i('captain_alert_nudge_minutes', 2),
    );
  }
}
