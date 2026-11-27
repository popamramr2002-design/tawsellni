/// Typed application error. Every repository converts transport / backend errors into
/// this type so the UI can show a meaningful Arabic message plus a retry action.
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

/// Maps backend error codes and thrown values to Arabic user-facing text.
class AppErrors {
  const AppErrors._();

  static const Map<String, String> _messages = {
    'OFFER_NOT_FOUND': 'هذا العرض لم يعد متاحًا.',
    'OFFER_NOT_PENDING': 'تم التعامل مع هذا العرض بالفعل.',
    'REQUEST_CLOSED': 'تم إغلاق الطلب بالفعل.',
    'REQUEST_NOT_FOUND': 'لم يعد الطلب موجودًا.',
    'DOCS_NOT_APPROVED': 'لا يمكنك استقبال الطلبات قبل اعتماد وثائقك.',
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

  static String message(Object error) {
    if (error is AppException) {
      return _messages[error.code] ?? error.message;
    }
    final String raw = error.toString();
    for (final String code in _messages.keys) {
      if (raw.contains(code)) return _messages[code]!;
    }
    return 'حدث خطأ غير متوقع. يرجى المحاولة مرة أخرى.';
  }
}
