import '../l10n/app_ar_strings.dart';
import '../l10n/app_localizations.dart';

/// Typed application error. Every repository converts transport / backend errors into
/// this type so the UI can show a meaningful message plus a retry action.
class AppException implements Exception {
  const AppException(this.message, {this.code, this.cause});

  final String message;
  final String? code;
  final Object? cause;

  factory AppException.network([Object? cause]) => AppException(
        'تعذّر الاتصال بالإنترنت. تحقّق من الشبكة وحاول مرة أخرى.',
        code: 'network',
        cause: cause,
      );

  factory AppException.unauthorized([Object? cause]) => AppException(
        'انتهت صلاحية الجلسة. يرجى تسجيل الدخول من جديد.',
        code: 'unauthorized',
        cause: cause,
      );

  factory AppException.unknown([Object? cause]) => AppException(
        'حدث خطأ غير متوقع. يرجى المحاولة مرة أخرى.',
        code: 'unknown',
        cause: cause,
      );

  factory AppException.backend(Object? cause, {String? message}) => AppException(
        message ?? 'تعذّر تنفيذ الطلب من الخادم.',
        code: 'backend',
        cause: cause,
      );

  @override
  String toString() => 'AppException($code): $message';
}

/// Maps backend error codes and thrown values to user-facing text.
///
/// Two layers, in this order:
///   1. the ARB key for the code (so English screens get English errors);
///   2. an Arabic fallback, used by call sites that have no `BuildContext`
///      (logs, background callbacks) and by screens not yet migrated.
///
/// Pass `context.l10n` from a screen: `AppErrors.message(error, context.l10n)`.
class AppErrors {
  const AppErrors._();

  /// Code → ARB key. Every entry also exists in [_messages].
  static const Map<String, String> _keys = <String, String>{
    'OFFER_NOT_FOUND': 'errorOfferNotFound',
    'OFFER_NOT_PENDING': 'errorOfferNotPending',
    'REQUEST_CLOSED': 'errorRequestClosed',
    'REQUEST_NOT_FOUND': 'errorRequestNotFound',
    'DOCS_NOT_APPROVED': 'errorDocsNotApproved',
    'female_driver_required': 'femaleDriverRequired',
    'TRIP_NOT_FOUND': 'errorTripNotFound',
    'NOT_TRIP_CAPTAIN': 'errorNotTripCaptain',
    'NOT_REQUEST_OWNER': 'errorNotRequestOwner',
    'TRIP_NOT_DELIVERED': 'errorTripNotDelivered',
    'rate_limited': 'errorRateLimited',
    'invalid_phone': 'errorInvalidPhone',
    'invalid_code': 'errorInvalidCode',
    'expired': 'errorCodeExpired',
    'no_code': 'errorNoCode',
    'too_many_attempts': 'errorTooManyAttempts',
    'delivery_failed': 'errorDeliveryFailed',
    'insufficient_stock': 'errorInsufficientStock',
    'not_authenticated': 'errorSessionExpired',
    'network': 'errorNetwork',
    'timeout': 'errorTimeout',
    'unauthorized': 'errorSessionExpired',
    'session_expired': 'errorSessionExpired',
    'backend': 'errorServer',
    'unknown': 'errorGeneric',
  };

  static const Map<String, String> _messages = <String, String>{
    'OFFER_NOT_FOUND': 'هذا العرض لم يعد متاحًا.',
    'OFFER_NOT_PENDING': 'تم التعامل مع هذا العرض بالفعل.',
    'REQUEST_CLOSED': 'تم إغلاق الطلب بالفعل.',
    'REQUEST_NOT_FOUND': 'لم يعد الطلب موجودًا.',
    'DOCS_NOT_APPROVED': 'لا يمكنك استقبال الطلبات قبل اعتماد وثائقك.',
    // 0043 raises this from `captain_accept_request` when the rider turned on
    // «سائقات فقط» (DEBT-033). Before this entry the captain saw the raw code,
    // because the accept failure goes through [message] and the code was unknown.
    'female_driver_required': 'الراكبة تفضل سائقة — لا يمكنك قبول هذه الرحلة.',
    'TRIP_NOT_FOUND': 'الرحلة غير موجودة.',
    'NOT_TRIP_CAPTAIN': 'هذه الرحلة ليست لك.',
    'NOT_REQUEST_OWNER': 'هذا الطلب ليس لك.',
    'TRIP_NOT_DELIVERED': 'لم يتم تأكيد التسليم بعد.',
    'rate_limited': 'انتظر قليلًا قبل طلب كود جديد.',
    'invalid_phone': 'رقم الهاتف غير صحيح.',
    'invalid_code': 'الكود غير صحيح. جرّب مرة أخرى.',
    'expired': 'انتهت صلاحية الكود. اطلب كودًا جديدًا.',
    'no_code': 'لم يتم إرسال كود لهذا الرقم.',
    'too_many_attempts': 'تم تجاوز عدد المحاولات. اطلب كودًا جديدًا.',
    'delivery_failed': 'تعذّر إرسال الكود. جرّب وسيلة أخرى.',
    'insufficient_stock': 'بعض الأصناف لم تعد متوفرة بالكمية المطلوبة.',
    'not_authenticated': 'يجب تسجيل الدخول للمتابعة.',
  };

  /// The Arabic text for a known backend code, or `null` when it is unknown.
  static String? known(String? code) => code == null ? null : _messages[code];

  /// Every code this map knows — used to pull a code out of a raw error body.
  static Iterable<String> get codes => _messages.keys;

  /// The code carried by [error]: an [AppException.code], or the first known
  /// code contained in a raw message (PostgREST returns `CODE: …`).
  static String? codeOf(Object error) {
    if (error is AppException && error.code != null) return error.code;
    final String raw = error.toString();
    for (final String code in _messages.keys) {
      if (raw.contains(code)) return code;
    }
    return null;
  }

  /// User-facing text. Without [l10n] the Arabic fallback is returned, which is
  /// what non-UI callers (loggers, isolates) want.
  static String message(Object error, [AppLocalizations? l10n]) {
    final String? code = codeOf(error);
    if (code != null) {
      final String? key = _keys[code];
      if (l10n != null && key != null) return l10n.t(key);
      if (_messages[code] != null) return _messages[code]!;
      // No `BuildContext` (logs, isolates): read the same Arabic the ARB holds
      // through the generated map instead of repeating the sentence here.
      if (key != null && kArabicStrings[key] != null) return kArabicStrings[key]!;
    }
    if (error is AppException) {
      // A backend message written for humans is a sentence; a bare token is a
      // code (`pg_error_23505`, `P0001`) and must never reach the screen.
      if (error.message.trim().contains(' ')) return error.message;
      return l10n?.t('errorGeneric') ?? kArabicStrings['errorGeneric']!;
    }
    return l10n?.t('errorGeneric') ?? kArabicStrings['errorGeneric']!;
  }
}
