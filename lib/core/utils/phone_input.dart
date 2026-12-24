import 'package:flutter/services.dart';

import 'formatters.dart';

/// Keeps a phone field in ASCII digits while the person types.
///
/// `FilteringTextInputFormatter.digitsOnly` drops the Arabic-Indic forms a
/// normal Arabic keyboard offers (٠١٢٣٤٥٦٧٨٩), so the key does nothing and the
/// field looks broken; a field without any formatter accepts them and then
/// fails its own check. Both are the same defect from two sides: the number
/// the person typed is a number. This converts instead of refusing, so what
/// arrives at the validator is what he meant.
class PhoneDigitsFormatter extends TextInputFormatter {
  const PhoneDigitsFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final String digits = Digits.only(newValue.text);
    if (digits == newValue.text) return newValue;
    return TextEditingValue(
      text: digits,
      selection: TextSelection.collapsed(offset: digits.length),
    );
  }
}
