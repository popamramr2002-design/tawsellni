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

  /// A number the field accepts, outside the range it accepts.
  outOfRange,
}

/// The rules, in one place, so two forms cannot disagree about what a phone
/// number is.
///
/// Every rule normalises before it judges: an Arabic-Indic digit is a digit, and
/// a field that refused «٠١٠» would be refusing a number the keyboard typed for
/// the reader. Normalising is the rule; refusing is the bug.
class FieldValidators {
  const FieldValidators._();

  /// Egyptian mobile: eleven digits, starting 01.
  ///
  /// The sentence that describes this rule reads these two, so the words and
  /// the check cannot disagree. The prefix stays a string rather than going
  /// through `Numbers`: it is a pattern, stated in the digits the check itself
  /// runs on, since every rule here normalises before it judges.
  static const int phoneLength = 11;
  static const String phonePrefix = '01';

  static FieldError? phone(
    String? value, {
    int length = phoneLength,
    String prefix = phonePrefix,
  }) {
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

  /// A model year: four digits, and between [from] and [to].
  ///
  /// The range is the rule, so it is here rather than in a snackbar on the save
  /// button: a year of 1840 is wrong while it is being typed, not when the form
  /// is submitted.
  static FieldError? year(
    String? value, {
    int from = 1980,
    int to = 2100,
    bool required = true,
  }) {
    final FieldError? digitsError =
        digits(value, minLength: 4, maxLength: 4, required: required);
    if (digitsError != null) return digitsError;
    final int parsed = int.parse(Numbers.western(value!).trim());
    if (parsed < from || parsed > to) return FieldError.outOfRange;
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
    // The prefix the rule checks, not a second copy of it typed into the ARB.
    final String sentence = context.l10n.t(
      'fieldError_${error.name}',
      <String, Object?>{'prefix': phonePrefix},
    );
    // The field's own name in front of it, so the message says what is wrong
    // with *this* field rather than with the form.
    return label == null ? sentence : '$label — $sentence';
  }
}
