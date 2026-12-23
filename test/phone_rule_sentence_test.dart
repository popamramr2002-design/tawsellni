import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/format/field_validators.dart';
import 'package:tawsellni/core/l10n/app_localizations.dart';

/// The sentence that describes the phone rule and the check that enforces it
/// read the same two constants.
///
/// They used to be two copies: `11` and `01` in FieldValidators.phone, and
/// «11 رقم يبدأ بـ 01» typed into the ARB. Changing the rule would have left
/// the sentence describing a rule the app no longer applies, and nothing would
/// have failed, because both halves are individually valid.
void main() {
  test('the sentence quotes the rule the validator runs', () {
    final AppLocalizations ar = AppLocalizations.fromMap(
      const Locale('ar'),
      AppLocalizations.parseArb(File('lib/l10n/app_ar.arb').readAsStringSync()),
    );
    final String sentence = ar.t('authInvalidPhone', <String, Object?>{
      'n': '${FieldValidators.phoneLength}',
      'prefix': FieldValidators.phonePrefix,
    });
    expect(sentence, contains('${FieldValidators.phoneLength}'));
    expect(sentence, contains(FieldValidators.phonePrefix));
  });

  test('the rule accepts a number of the length it quotes', () {
    expect(FieldValidators.phone('0101234567'), FieldError.tooShort);
    expect(FieldValidators.phone('01012345678'), isNull);
    expect(FieldValidators.phone('01012345678') == null, isTrue);
    expect(FieldValidators.phoneLength, 11);
    expect(FieldValidators.phonePrefix, '01');
  });
}
