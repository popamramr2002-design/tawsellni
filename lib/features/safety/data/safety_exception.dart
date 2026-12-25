import '../../../core/errors/app_exception.dart';
import 'safety_settings.dart';

/// Failure raised by the safety layer. Every repository method converts
/// transport/backend errors into this type so the UI can show one Arabic message
/// and roll the optimistic change back.
class SafetyException implements Exception {
  const SafetyException(this.message, {this.code, this.cause});

  final String message;
  final String? code;
  final Object? cause;

  /// The prefix says what failed; the rest names why.
  ///
  /// A refused realtime join, a dropped table, an expired session and a dead
  /// network all used to arrive as «تحقّق من الاتصال», which is how a JWT
  /// failure cost an hour of looking at the owner's phone.
  static const String _loadFailed = 'تعذّر تحميل إعدادات الأمان.';

  factory SafetyException.load([Object? cause]) => SafetyException(
        cause == null
            ? _loadFailed
            : '$_loadFailed ${AppException.from(cause).message}',
        code: 'safety_load_failed',
        cause: cause,
      );

  factory SafetyException.save([Object? cause]) => SafetyException(
        'لم يتم حفظ الإعداد. أعدنا القيمة السابقة، حاول مرة أخرى.',
        code: 'safety_save_failed',
        cause: cause,
      );

  factory SafetyException.invalid(String message) =>
      SafetyException(message, code: 'safety_invalid_input');

  factory SafetyException.contactsFull() => const SafetyException(
        'لا يمكن إضافة أكثر من ${SafetySettings.maxContacts} جهات اتصال.',
        code: 'safety_contacts_full',
      );

  @override
  String toString() => 'SafetyException($code): $message';
}
