import '../../core/utils/json_utils.dart';

class AppSettings {
  const AppSettings({
    this.commissionDelivery = 12,
    this.commissionRides = fallbackCommissionRides,
    this.commissionCraftsman = 8,
    this.commissionTutoring = 10,
    this.commissionFood = 5,
    this.otpCodeLength = 6,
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
    this.minRatingToReceive = 4,
    this.insuranceRequired = false,
    this.insuranceMinTrips = 50,
    this.insurancePaidBy = 'platform',
    this.kitchenDepositPercent = 0,
    this.kitchenDepositMin = 0,
    this.kitchenDepositMax = 0,
    this.instaPayAddress = '',
    this.paymentInstaPay = false,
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

  /// How many digits a login code has. Six, from the panel
  /// (`app_settings.otp_code_length`); the fallback is what a database that has
  /// never been edited issues, not a value the app decides.
  final int otpCodeLength;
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

  /// The captain's location window is deliberately **not** here. It used to be,
  /// as a parsed field with a 60-second default, and nothing read it: the panel
  /// wrote the number and the app held its own copy of the same number. Since
  /// 20270300 the window comes from the server with the availability answer
  /// (`my_captain_availability().validity_seconds`), so there is one source and
  /// no default that can quietly disagree with it.
  final double minRatingToReceive;
  final bool insuranceRequired;
  final int insuranceMinTrips;
  final String insurancePaidBy;

  /// The kitchen deposit, as the owner sets it in the panel: a percentage of
  /// the order total, clamped between a floor and a ceiling in pounds.
  ///
  /// Read from `kitchen_deposit_percent`, `kitchen_deposit_min` and
  /// `kitchen_deposit_max`, which are the same three rows
  /// `kitchen_deposit_for(total)` reads on the server — so the number the
  /// checkout shows and the number the order is charged cannot drift.
  ///
  /// **Zero means the deposit is switched off**, and the checkout then draws no
  /// payment step at all. Zero is also what an unreadable setting looks like,
  /// which is why the checkout asks the server for the amount rather than
  /// pricing it here.
  final double kitchenDepositPercent;
  final double kitchenDepositMin;
  final double kitchenDepositMax;

  /// The InstaPay address the customer transfers to. **Empty means the owner
  /// has not set one**, and the checkout hides InstaPay entirely: a placeholder
  /// address is money sent to nobody. It is never filled in from a constant, a
  /// phone number or a default.
  final String instaPayAddress;

  /// Whether InstaPay is offered at all: the owner's toggle AND a real address.
  bool get instaPayAvailable =>
      instaPayAddress.trim().isNotEmpty && paymentInstaPay;

  /// The owner's per-method switch from the panel's payments row.
  final bool paymentInstaPay;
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

    /// The `payments` row is one jsonb object, not one row per method, so its
    /// keys are read through this rather than through `flat`.
    Map<String, dynamic> payments = const <String, dynamic>{};
    final dynamic rawPayments = flat['payments'];
    if (rawPayments is Map) {
      payments = Map<String, dynamic>.from(rawPayments);
    }
    final List<dynamic> enabled = payments['enabled'] is List
        ? payments['enabled'] as List<dynamic>
        : const <dynamic>[];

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
      commissionFood: n('commission_food', 5),
      otpCodeLength: i('otp_code_length', 6),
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
      minRatingToReceive: n('min_rating_to_receive', 4),
      insuranceRequired: b('insurance_required', false),
      insuranceMinTrips: i('insurance_min_trips', 50),
      insurancePaidBy: s('insurance_paid_by', 'platform'),
      // No fallback percentage and no fallback address: a deposit the panel has
      // not priced is priced by the server, and an address the panel has not
      // set hides the option. Both zeros here mean «not known», never «free».
      kitchenDepositPercent: n('kitchen_deposit_percent', 0),
      kitchenDepositMin: n('kitchen_deposit_min', 0),
      kitchenDepositMax: n('kitchen_deposit_max', 0),
      instaPayAddress: (payments['instapay_address'] ?? '').toString().trim(),
      // A payments row with no `enabled` list predates the switch; the panel
      // writes one, and 0021 backfilled instapay into it. No list means the
      // method is not offered rather than offered by default.
      paymentInstaPay: enabled.contains('instapay'),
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
