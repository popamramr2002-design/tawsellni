import 'package:material_ui/material_ui.dart';

import '../l10n/locale_controller.dart';
import 'numbers.dart';

/// What is wrong with a field, as a code rather than a sentence.
///
/// The app used to answer every bad input with one of two sentences: «بيانات غير
/// صحيحة» or nothing at all. A message that could describe any failure tells the
/// reader nothing about what to change, and it is the same shape as the kitchen
/// switch that spent an evening saying «حصلت مشكلة».
///
/// A code, not a string, because the sentence belongs in the ARB and the rule
/// belongs here: a validator in `lib/` cannot read the locale, and a screen
/// should not be writing validation prose.
enum FieldError {
  /// Nothing entered.
  required,

  /// Letters (or anything else) where a number belongs.
  notANumber,

  /// Fewer characters than the field needs.
  tooShort,

  /// More characters than the field allows.
  tooLong,

  /// The right length, the wrong shape: an Egyptian mobile not starting 01.
  badPrefix,

  /// A number that cannot be negative, below zero.
  negative,

  /// A price or a count with a fraction where a whole number belongs.
  notAWholeNumber,
}

/// The rules, in one place, so two forms cannot disagree about what a phone
/// number is.
///
/// Every rule normalises before it judges: an Arabic-Indic digit is a digit, and
/// a field that refused «٠١٠» would be refusing a number the keyboard typed for
/// the reader. Normalising is the rule; refusing is the bug.
class FieldValidators {
  const FieldValidators._();

  /// Egyptian mobile: 11 digits, starting 01.
  static FieldError? phone(String? value, {int length = 11, String prefix = '01'}) {
    final String text = Numbers.western(value ?? '').trim();
    if (text.isEmpty) return FieldError.required;
    if (!RegExp(r'^\d+$').hasMatch(text)) return FieldError.notANumber;
    if (text.length < length) return FieldError.tooShort;
    if (text.length > length) return FieldError.tooLong;
    if (!text.startsWith(prefix)) return FieldError.badPrefix;
    return null;
  }

  /// Digits only, with an optional range.
  static FieldError? digits(
    String? value, {
    int? minLength,
    int? maxLength,
    bool required = true,
  }) {
    final String text = Numbers.western(value ?? '').trim();
    if (text.isEmpty) return required ? FieldError.required : null;
    if (!RegExp(r'^\d+$').hasMatch(text)) return FieldError.notANumber;
    if (minLength != null && text.length < minLength) return FieldError.tooShort;
    if (maxLength != null && text.length > maxLength) return FieldError.tooLong;
    return null;
  }

  /// A money amount: digits with at most one decimal separator.
  static FieldError? amount(String? value, {bool required = true, bool wholeOnly = false}) {
    final String text = Numbers.western(value ?? '').trim();
    if (text.isEmpty) return required ? FieldError.required : null;
    if (text.startsWith('-')) return FieldError.negative;
    if (wholeOnly && text.contains('.')) return FieldError.notAWholeNumber;
    if (!RegExp(r'^\d+(\.\d+)?$').hasMatch(text)) return FieldError.notANumber;
    return null;
  }

  /// Free text that only has to exist.
  static FieldError? text(String? value, {int? minLength, int? maxLength}) {
    final String trimmed = (value ?? '').trim();
    if (trimmed.isEmpty) return FieldError.required;
    if (minLength != null && trimmed.length < minLength) return FieldError.tooShort;
    if (maxLength != null && trimmed.length > maxLength) return FieldError.tooLong;
    return null;
  }

  /// The sentence for a code, in the reader's language.
  ///
  /// [label] is the field's own name («رقم الموبايل»), so the message says what
  /// is wrong with *that* field rather than with "the form".
  static String message(BuildContext context, FieldError error, {String? label}) {
    final String sentence = context.l10n.t('fieldError_${error.name}');
    // The field's own name in front of it, so the message says what is wrong
    // with *this* field rather than with the form.
    return label == null ? sentence : '$label — $sentence';
  }
}
