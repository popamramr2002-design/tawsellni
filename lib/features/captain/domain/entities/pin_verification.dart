/// Answer of the ride-PIN check, from either `verify_ride_pin` (Supabase) or
/// the demo gate in `CaptainRepository`.
///
/// [code] mirrors the SQL function's `code` field exactly, so a screen can map
/// one enum onto the same message whichever backend answered:
/// `ok · wrong · locked · no_pin · forbidden · trip_not_found · unauthorized`.
enum PinCode { ok, wrong, locked, noPin, forbidden, tripNotFound, unauthorized }

class PinVerification {
  const PinVerification({
    required this.ok,
    required this.code,
    this.remaining = 0,
    this.retryAfter = 0,
  });

  final bool ok;
  final PinCode code;

  /// Attempts left before the 60-second lockout (0 while locked).
  final int remaining;

  /// Seconds until the lockout ends; only meaningful when [isLocked].
  final int retryAfter;

  bool get isLocked => code == PinCode.locked;

  static const int maxAttempts = 3;
  static const int lockoutSeconds = 60;

  /// Arabic message for the failure the captain sees.
  String get message => switch (code) {
        PinCode.ok => 'تم التحقق',
        PinCode.wrong => 'رمز غير صحيح. باقي $remaining محاولة.',
        PinCode.locked => 'محاولات كثيرة. انتظر $retryAfter ثانية.',
        PinCode.noPin => 'لا يوجد رمز لهذه الرحلة. اطلب من الراكب إظهاره.',
        PinCode.forbidden => 'هذه الرحلة ليست لك.',
        PinCode.tripNotFound => 'الرحلة غير موجودة.',
        PinCode.unauthorized => 'سجّل الدخول أولًا.',
      };

  factory PinVerification.fromJson(Map<String, dynamic> json) {
    final String raw = (json['code'] ?? '').toString();
    return PinVerification(
      ok: json['ok'] == true,
      code: switch (raw) {
        'ok' => PinCode.ok,
        'wrong' => PinCode.wrong,
        'locked' => PinCode.locked,
        'no_pin' => PinCode.noPin,
        'forbidden' => PinCode.forbidden,
        'trip_not_found' => PinCode.tripNotFound,
        _ => PinCode.unauthorized,
      },
      remaining: json['remaining'] is num ? (json['remaining'] as num).toInt() : 0,
      retryAfter: json['retry_after'] is num ? (json['retry_after'] as num).toInt() : 0,
    );
  }

  static const PinVerification wrong = PinVerification(
    ok: false,
    code: PinCode.wrong,
    remaining: maxAttempts - 1,
  );
}
