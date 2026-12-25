import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/l10n/app_ar_strings.dart';
import 'package:tawsellni/core/l10n/app_localizations.dart';

/// A missing value must never reach a page as `{amount}`.
///
/// The receipt and the captain's card both print sentences with a number inside
/// them, and the number comes from a row. A row that predates the column, or a
/// call site that forgets to pass the argument, used to leave the braces in the
/// text — on a customer's printed receipt. A gap is a missing number; braces are
/// a missing number that looks like a broken app.
void main() {
  late AppLocalizations l10n;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await AppLocalizations.preload();
    l10n = await AppLocalizations.delegate.load(const Locale('ar'));
  });

  test('a supplied value is printed', () {
    final String text = l10n.t('captainCollectFromCustomer',
        <String, Object?>{'amount': '123'});
    expect(text, contains('123'));
    expect(text.contains('{'), isFalse);
  });

  test('a missing value leaves a gap, not a placeholder', () {
    final String text = l10n.t('captainCollectFromCustomer');
    expect(text.contains('{'), isFalse);
    expect(text.contains('amount'), isFalse);
    expect(text.trim(), isNotEmpty);
  });

  test('every placeholder in the ARB survives a call with no arguments', () {
    // Not a translation check: this is the "operator sees braces" test, run over
    // every key that carries a placeholder rather than the three we remembered.
    for (final MapEntry<String, String> entry in kArabicStrings.entries) {
      if (!entry.value.contains('{')) continue;
      final String rendered = l10n.t(entry.key);
      expect(rendered.contains('{'), isFalse,
          reason: '${entry.key} printed a placeholder: $rendered');
    }
  });
}
