import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart'
    show FunctionException, PostgrestException;

import '../l10n/app_ar_strings.dart';
import '../l10n/app_localizations.dart';
import '../network/bounded_read.dart';
import '../observability/app_logger.dart';
import '../resilience/circuit_breaker.dart';
import '../observability/client_error_log.dart';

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

  /// A request that reached the server and failed there.
  ///
  /// [code] names the operation (`school_invoices_load`), and it is the fact the
  /// screen turns into a sentence. The classified cause outranks it when it is
  /// strictly more specific: a phone that never reached the server, a session
  /// that expired, or a refusal the app already knows by code. `backend`,
  /// `unknown` and `validation` are labels rather than causes, so the operation
  /// keeps the sentence there: «تعذّر تحميل فواتير المدرسة» is worth more
  /// than «حدث خطأ غير متوقع».
  factory AppException.backend(Object? cause, {String? code, String? message}) {
    final _Cause classified = _classify(cause ?? '');
    // `validation` is a label, not a cause: a constraint that refused a write
    // says nothing about which request it was, so the operation keeps the
    // sentence. It stays in `_keys` so a bare validation with no operation
    // still reads as a sentence rather than as «حدث خطأ غير متوقع».
    final bool specific = AppErrors.codes.contains(classified.code) &&
        classified.code != 'backend' &&
        classified.code != 'unknown' &&
        classified.code != 'validation';
    final String resolved = specific ? classified.code : (code ?? 'backend');
    return AppException(
      message ?? AppErrors.sentenceFor(resolved),
      code: resolved,
      cause: cause,
    );
  }

  /// The failure behind a caught error, as a sentence that names its cause.
  ///
  /// Four different things can happen to one request, and a person needs to
  /// tell them apart: the phone has no connection, the connection is too slow
  /// to answer, the server refused the request, the server failed. A repository
  /// that collapses them into one sentence leaves the person unable to tell
  /// "wait for signal" from "you are not allowed" from "check your data", and
  /// leaves support with nothing to diagnose.
  ///
  /// The original error is kept as [cause] and logged with its stack, so the
  /// screen can show one sentence while the report keeps every fact. Codes the
  /// app already knows (`OFFER_NOT_FOUND`, `TRIP_NOT_STARTED`, …) pass through
  /// untouched: their sentences are the specific ones, not a fallback.
  factory AppException.from(
    Object error, {
    StackTrace? stack,
    String? operation,
  }) {
    if (error is AppException) {
      AppLogger.instance.error(
        'request_failed',
        data: <String, Object?>{
          if (operation != null) 'operation': operation,
          'code': error.code ?? 'unknown',
          'error_type': error.cause?.runtimeType.toString() ?? error.runtimeType.toString(),
        },
        error: error.cause ?? error,
        stack: stack,
      );
      return error;
    }
    final _Cause cause = _classify(error);
    AppLogger.instance.error(
      'request_failed',
      data: <String, Object?>{
        if (operation != null) 'operation': operation,
        'code': cause.code,
        'error_type': error.runtimeType.toString(),
      },
      error: error,
      stack: stack,
    );
    return AppException(
      cause.message ?? AppErrors.sentenceFor(cause.code),
      code: cause.code,
      cause: error,
    );
  }

  /// What kind of failure [error] is.
  ///
  /// Transport failures are recognised by their type name and message rather
  /// than by importing `dart:io`, which does not exist on the web build. The
  /// backend failures are the two Supabase exception types the repositories
  /// already catch, read through their own fields instead of guessing.
  static _Cause _classify(Object error) {
    if (error is ReadTimedOut || error is TimeoutException) {
      return const _Cause('timeout');
    }
    if (error is CircuitOpenException) {
      // The breaker stopped calling a gateway that kept failing. From the
      // person's side that is the same weather as a slow connection.
      return const _Cause('timeout');
    }
    final String type = error.runtimeType.toString();
    final String text = error.toString();
    if (type.contains('SocketException') ||
        type.contains('ClientException') ||
        text.contains('Failed host lookup') ||
        text.contains('XMLHttpRequest error') ||
        text.contains('Connection refused') ||
        text.contains('Connection reset') ||
        text.contains('Connection closed') ||
        text.contains('Network is unreachable')) {
      return const _Cause('network');
    }

    // The database answered and refused, and said why in its own code.
    if (error is PostgrestException) {
      final String code = error.code ?? '';
      final String? known = _knownIn(<String?>[code, error.message]);
      if (known != null) return _Cause(known);
      if (code == '42501' || code == '401' || code == '403') {
        return const _Cause('unauthorized');
      }
      if (code.startsWith('P0')) {
        // `raise exception '…'` — the sentence was written for a person.
        return _Cause('backend', message: _human(error.message));
      }
      // Each constraint keeps its own cause. Collapsing them all into
      // `validation` meant a captain whose live trip blocked his next accept
      // read «حدث خطأ غير متوقع»: a cause with no sentence is worse than a
      // vague one, and one shared sentence would have to lie about which
      // constraint fired. The Postgres message names an index and is useless to
      // a person, so it stays in the log where the cause code is recorded.
      if (code == '23505') return const _Cause('duplicate');
      if (code == '23503') return const _Cause('missing_reference');
      if (code == '23502') return const _Cause('missing_value');
      if (code == '23514') return const _Cause('refused_value');
      if (code == '22P02' || code == '22007' || code == '22003') {
        return const _Cause('bad_value');
      }
      if (code == 'validation') return const _Cause('validation');
      return const _Cause('backend');
    }

    // An edge function answered with an HTTP status.
    if (error is FunctionException) {
      final String? known = _knownIn(<String?>[_text(error.details)]);
      if (known != null) return _Cause(known);
      if (error.status >= 500) return const _Cause('backend');
      if (error.status == 401 || error.status == 403) {
        return const _Cause('unauthorized');
      }
      return const _Cause('validation');
    }

    // A programming error: there is no user-actionable cause, and the stack in
    // the log is the diagnosis.
    return const _Cause('unknown');
  }

  /// A field rendered for the code scan, whatever type it arrived as.
  static String? _text(Object? value) {
    if (value == null) return null;
    if (value is String) return value;
    return value.toString();
  }

  /// The first known code contained in [candidates].
  static String? _knownIn(List<String?> candidates) {
    for (final String? candidate in candidates) {
      if (candidate == null || candidate.isEmpty) continue;
      for (final String code in AppErrors.codes) {
        if (candidate.contains(code)) return code;
      }
    }
    return null;
  }

  /// [message] when it is a sentence written for a person, else `null`.
  ///
  /// A bare token (`pg_error_23505`, `P0001`) must never reach a screen; a
  /// sentence must never be replaced by a fallback.
  static String? _human(String? message) {
    if (message == null) return null;
    final String trimmed = message.trim();
    return trimmed.contains(' ') ? trimmed : null;
  }

  @override
  String toString() => 'AppException($code): $message';
}

/// A classified failure: the code the app knows it by, and the sentence the
/// backend wrote itself when it wrote one for a person.
class _Cause {
  const _Cause(this.code, {this.message});

  final String code;
  final String? message;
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

  /// Code → ARB key. Legacy entries also exist in [_messages]; newer ones
  /// (0057's lifecycle gates) rely on the ARB alone and reach Arabic through
  /// `kArabicStrings`, so no duplicate sentence lives in this file.
  static const Map<String, String> _keys = <String, String>{
    // The kitchen gate's own codes (20270250). `set_kitchen_open` answers with
    // one of these, so the cook's switch says what is missing instead of
    // «حصلت مشكلة».
    'documents_pending': 'kitchenError_documents_pending',
    'kitchen_not_public': 'kitchenError_kitchen_not_public',
    'kitchen_closed': 'kitchenError_kitchen_closed',
    'OFFER_NOT_FOUND': 'errorOfferNotFound',
    'OFFER_NOT_PENDING': 'errorOfferNotPending',
    'REQUEST_CLOSED': 'errorRequestClosed',
    'REQUEST_NOT_FOUND': 'errorRequestNotFound',
    'DOCS_NOT_APPROVED': 'errorDocsNotApproved',
    // The availability refusals (20270300) arrive as codes, because a sentence
    // raised in SQL reaches an English screen in Arabic and cannot be changed
    // without a migration. Each one has its words in the ARB, and the screen
    // that shows it also carries the button that fixes it.
    'LOCATION_MISSING': 'captainLocationOff',
    'LOCATION_STALE': 'captainLocationStopped',
    'CAPTAIN_NOT_AVAILABLE': 'captainNotAvailable',
    // Three refusals the captain could meet with no sentence at all: the code
    // reached him as «حدث خطأ غير متوقع».
    'VEHICLE_NOT_APPROVED': 'captainVehicleNotApproved',
    'WALLET_BELOW_LIMIT': 'captainWalletBelowLimit',
    'REQUEST_NOT_DUE': 'captainRequestNotDue',
    // A missing panel row is the operator's problem, not the captain's: he gets
    // the server sentence, and the log carries the code.
    'CAPTAIN_LOCATION_WINDOW_MISSING': 'errorServer',
    'female_driver_required': 'femaleDriverRequired',
    'TRIP_NOT_FOUND': 'errorTripNotFound',
    'NOT_TRIP_CAPTAIN': 'errorNotTripCaptain',
    'NOT_REQUEST_OWNER': 'errorNotRequestOwner',
    'TRIP_NOT_DELIVERED': 'errorTripNotDelivered',
    // 0057 gates the ride lifecycle in the database; without a key these codes
    // collapsed into the repository's generic sentence and the captain could not
    // tell a wrong PIN from a two-minute rule.
    'TOO_EARLY_TO_COMPLETE': 'captainRideTooShort',
    'PIN_NOT_VERIFIED': 'captainRidePinNotVerified',
    'TRIP_NOT_STARTED': 'captainRideNotStarted',
    'INVALID_TRANSITION': 'captainRideInvalidStep',
    'rate_limited': 'errorRateLimited',
    'invalid_phone': 'errorInvalidPhone',
    'invalid_code': 'errorInvalidCode',
    'expired': 'errorCodeExpired',
    'no_code': 'errorNoCode',
    'too_many_attempts': 'errorTooManyAttempts',
    'delivery_failed': 'errorDeliveryFailed',
    'insufficient_stock': 'errorInsufficientStock',
    'insufficient_balance': 'errorInsufficientBalance',
    'not_authenticated': 'errorSessionExpired',
    'network': 'errorNetwork',
    'timeout': 'errorTimeout',
    'unauthorized': 'errorSessionExpired',
    'session_expired': 'errorSessionExpired',
    'backend': 'errorServer',
    'unknown': 'errorGeneric',
    // Database refusals, one sentence per cause. These used to collapse into a
    // single `validation` code with no sentence at all, so every constraint in
    // the app ended at «حدث خطأ غير متوقع».
    'duplicate': 'errorDuplicate',
    'missing_reference': 'errorMissingReference',
    'missing_value': 'errorMissingValue',
    'refused_value': 'errorRefusedValue',
    'bad_value': 'errorBadValue',
    'validation': 'errorValidation',
    'email_exists': 'authEmailExists',
    'email_invalid': 'authEmailInvalid',
    'weak_password': 'authPasswordShort',
    'signup_disabled': 'authEmailSignUpFailed',
    'wallet_attach_proof': 'walletAttachProof',
    // The vehicle catalogue: a refusal that a parcel needs a vehicle, and the
    // three reads that fill the pickers and the request feed. Their sentences
    // live in the ARB alone; the repositories hand out the Arabic through
    // `kArabicStrings` so no copy is duplicated in a data file.
    'ship_vehicle_required': 'errorShipVehicleRequired',
    'vehicle_types_load_failed': 'errorVehicleTypesLoad',
    'service_vehicle_types_load_failed': 'errorServiceVehicleTypesLoad',
    'services_vehicle_types_load_failed': 'errorServicesVehicleTypesLoad',
    'already_taken': 'errorAlreadyTaken',
    'auth_account_delete': 'errorAuthAccountDelete',
    'auth_email_change': 'errorAuthEmailChange',
    'auth_password_change': 'errorAuthPasswordChange',
    'auth_profile_update': 'errorAuthProfileUpdate',
    'auth_reset_email_send': 'errorAuthResetEmailSend',
    'auth_role_switch': 'errorAuthRoleSwitch',
    'auth_roles_save': 'errorAuthRolesSave',
    'auth_sign_in': 'errorAuthSignIn',
    'captain_earnings_load': 'errorCaptainEarningsLoad',
    'captain_location_update': 'errorCaptainLocationUpdate',
    'captain_nearby_requests_load': 'errorCaptainNearbyRequestsLoad',
    'captain_offer_submit': 'errorCaptainOfferSubmit',
    'captain_only': 'errorCaptainOnly',
    'captain_profile_load': 'errorCaptainProfileLoad',
    'captain_school_service_update': 'errorCaptainSchoolServiceUpdate',
    'captain_stats_load': 'errorCaptainStatsLoad',
    'captain_trip_code_verify': 'errorCaptainTripCodeVerify',
    'captain_trip_complete': 'errorCaptainTripComplete',
    'captain_trip_status_update': 'errorCaptainTripStatusUpdate',
    'docs_document_save': 'errorDocsDocumentSave',
    'docs_image_upload': 'errorDocsImageUpload',
    'docs_status_load': 'errorDocsStatusLoad',
    'docs_vehicle_activate': 'errorDocsVehicleActivate',
    'docs_vehicle_deactivate': 'errorDocsVehicleDeactivate',
    'docs_vehicle_save': 'errorDocsVehicleSave',
    'invalid_payment_method': 'errorInvalidPaymentMethod',
    'invoice_not_payable': 'errorInvoiceNotPayable',
    'line_closed': 'errorLineClosed',
    'not_owner': 'errorNotOwner',
    'orders_cancel': 'errorOrdersCancel',
    'orders_create': 'errorOrdersCreate',
    'orders_rate_submit': 'errorOrdersRateSubmit',
    'orders_receipt_confirm': 'errorOrdersReceiptConfirm',
    'orders_service_types_load': 'errorOrdersServiceTypesLoad',
    'orders_trips_load': 'errorOrdersTripsLoad',
    'school_absence_history_load': 'errorSchoolAbsenceHistoryLoad',
    'school_absence_report': 'errorSchoolAbsenceReport',
    'school_attendance_mark': 'errorSchoolAttendanceMark',
    'school_captain_lines_load': 'errorSchoolCaptainLinesLoad',
    'school_children_load': 'errorSchoolChildrenLoad',
    'school_invoice_pay': 'errorSchoolInvoicePay',
    'school_invoices_load': 'errorSchoolInvoicesLoad',
    'school_line_accept': 'errorSchoolLineAccept',
    'school_line_load': 'errorSchoolLineLoad',
    'school_lines_available_load': 'errorSchoolLinesAvailableLoad',
    'school_message_send': 'errorSchoolMessageSend',
    'school_messages_load': 'errorSchoolMessagesLoad',
    'school_seat_prepare': 'errorSchoolSeatPrepare',
    'school_seat_submit': 'errorSchoolSeatSubmit',
    'school_student_load': 'errorSchoolStudentLoad',
    'school_student_save': 'errorSchoolStudentSave',
    'school_student_trip_load': 'errorSchoolStudentTripLoad',
    'school_subscribe_submit': 'errorSchoolSubscribeSubmit',
    'school_subscription_status_update': 'errorSchoolSubscriptionStatusUpdate',
    'school_subscriptions_load': 'errorSchoolSubscriptionsLoad',
    'schools_load': 'errorSchoolsLoad',
    'support_complaint_send': 'errorSupportComplaintSend',
    'captain_delivery_proof_send': 'errorCaptainDeliveryProofSend',
    'captain_delivery_code_verify': 'errorCaptainDeliveryCodeVerify',
    'support_chat_open': 'errorSupportChatOpen',
    'support_chat_load': 'errorSupportChatLoad',
    'support_message_send': 'errorSupportMessageSend',
  };

  static const Map<String, String> _messages = <String, String>{
    'OFFER_NOT_FOUND': 'هذا العرض لم يعد متاحًا.',
    'OFFER_NOT_PENDING': 'تم التعامل مع هذا العرض بالفعل.',
    'REQUEST_CLOSED': 'الطلب اتاخد.',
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
    // 0073 and 0075 gate the delivery step in the database. Without these two
    // the captain only saw «تعذّر إتمام الرحلة» and could not tell a missing
    // photo from an unverified or expired code.
    'PROOF_REQUIRED': 'لم تُسجَّل صورة التسليم على هذه الرحلة. أرفق الصورة ثم أتمّ التسليم.',
    'DELIVERY_CODE_NOT_VERIFIED':
        'رمز التسليم غير مُتحقَّق أو انتهت صلاحيته (١٠ دقائق). أدخل الرمز ثم أتمّ التسليم.',
    'rate_limited': 'انتظر قليلًا قبل طلب كود جديد.',
    'invalid_phone': 'رقم الهاتف غير صحيح.',
    'invalid_code': 'الكود غير صحيح. جرّب مرة أخرى.',
    'expired': 'انتهت صلاحية الكود. اطلب كودًا جديدًا.',
    'no_code': 'لم يتم إرسال كود لهذا الرقم.',
    'too_many_attempts': 'تم تجاوز عدد المحاولات. اطلب كودًا جديدًا.',
    'delivery_failed': 'تعذّر إرسال الكود. جرّب وسيلة أخرى.',
    'insufficient_stock': 'بعض الأصناف لم تعد متوفرة بالكمية المطلوبة.',
    'not_authenticated': 'يجب تسجيل الدخول للمتابعة.',
    'role_suspended': 'تم حظر هذا الدور من الإدارة. تواصل مع الدعم.',
    'role_not_held': 'هذا الدور غير مسجل على حسابك.',
    'role_not_approved': 'هذا الدور غير معتمد بعد.',
  };

  /// The Arabic text for a known backend code, or `null` when it is unknown.
  static String? known(String? code) => code == null ? null : _messages[code];

  /// The sentence for a code, from whichever layer holds it, and never a token.
  ///
  /// Used where there is no `BuildContext` and by [AppException.from] to give a
  /// classified failure its words.
  static String sentenceFor(String code) {
    final String? legacy = _messages[code];
    if (legacy != null) return legacy;
    final String? key = _keys[code];
    if (key != null) {
      final String? fromArb = kArabicStrings[key];
      if (fromArb != null) return fromArb;
    }
    return kArabicStrings['errorGeneric']!;
  }

  /// Every code this map knows — used to pull a code out of a raw error body.
  ///
  /// Both maps: [_keys] also carries codes that are localised purely through the
  /// ARB (0057's lifecycle gates), and they must still be recognised on the wire.
  static Iterable<String> get codes => <String>{..._messages.keys, ..._keys.keys};

  /// The code carried by [error]: an [AppException.code], or the first known
  /// code contained in a raw message (PostgREST returns `CODE: …`).
  ///
  /// `AppException.backend` labels everything `backend`, which hid the real
  /// database code; the underlying cause is scanned first so `TOO_EARLY_TO_COMPLETE`
  /// reaches the captain as a sentence instead of a generic failure.
  static String? codeOf(Object error) {
    if (error is AppException) {
      final String? code = error.code;
      if (code != null && code != 'backend') return code;
      final Object? cause = error.cause;
      if (cause != null) {
        final String? fromCause = _scan(cause.toString());
        if (fromCause != null) return fromCause;
      }
      return code;
    }
    return _scan(error.toString());
  }

  static String? _scan(String raw) {
    for (final String code in codes) {
      if (raw.contains(code)) return code;
    }
    return null;
  }

  /// User-facing text. Without [l10n] the Arabic fallback is returned, which is
  /// what non-UI callers (loggers, isolates) want.
  static String message(
    Object error, [
    AppLocalizations? l10n,
    String? screen,
    String? target,
  ]) {
    final String? code = codeOf(error);
    // Every user-facing failure passes through here to get its sentence, so
    // this is the funnel the error log needs: a screen that shows an error
    // cannot forget to record it. `screen` and `target` are optional — an old
    // call site still records the code and the kind, which is the part that
    // names the defect.
    ClientErrorLog.record(
      screen: screen ?? 'unknown',
      kind: error is AppException ? (error.code ?? 'unknown') : 'unknown',
      target: target,
      code: code,
    );
    // A code we know names the failure precisely, so it wins over whatever a
    // repository wrapped it in. `backend` is not one of those: it is the label
    // for "it failed on the way to the server", and a repository's own sentence
    // («تعذّر حفظ الوثيقة») says strictly more than the label does. This used to
    // fall through to the label and print «خطأ في الخادم — نعمل على إصلاحه» at
    // all 65 sites that pass a specific message, including on a phone with no
    // connection, where the server was never asked.
    if (code != null && code != 'backend') {
      final String? key = _keys[code];
      if (l10n != null && key != null) return l10n.t(key);
      if (_messages[code] != null) return _messages[code]!;
      // No `BuildContext` (logs, isolates): read the same Arabic the ARB holds
      // through the generated map instead of repeating the sentence here.
      if (key != null && kArabicStrings[key] != null) return kArabicStrings[key]!;
    }
    if (error is AppException) {
      // A backend message written for humans is a sentence; a bare token is a
      // code (`pg_error_23505`, `P0001`) and must never reach the screen. When
      // the exception carries a code we know, its sentence names the cause;
      // only an exception with nothing to say falls back to «حدث خطأ غير متوقع».
      if (error.message.trim().contains(' ')) return error.message;
      final String? key = error.code == null ? null : _keys[error.code];
      if (l10n != null && key != null) return l10n.t(key);
      return sentenceFor(error.code ?? 'unknown');
    }
    if (code == 'backend') {
      return l10n?.t('errorServer') ?? sentenceFor('backend');
    }
    return l10n?.t('errorGeneric') ?? kArabicStrings['errorGeneric']!;
  }
}
