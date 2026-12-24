import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'support/i18n_scanner.dart';

/// DEBT-038 — the app is not yet 100 % ARB-driven, so instead of pretending it
/// is, this test freezes the current count of hard-coded Arabic literals.
///
///   * A file that is not in the baseline must have **zero** Arabic literals.
///   * A file in the baseline may go down (migration) but never up.
///   * Rewriting the baseline is a deliberate act: delete the JSON file, run the
///     test once to regenerate, then review the diff.
// Allowances that are deliberate, and why — the baseline JSON cannot carry a
// comment, so it lives here:
//
//   * lib/features/support/domain/entities/support_models.dart — eight enum
//     labels. Every other status label in this app is a `label` getter on the
//     model, not an ARB entry; making the support enums the exception would be
//     a worse inconsistency than the literals themselves.
//   * lib/features/support/data/support_repository.dart — five messages thrown
//     as `AppException` from a data layer with no `BuildContext`. They need the
//     error-code layer `AppErrors.message` already implies, which changes what
//     the screen receives; tracked, not forgotten.
//
// Both counts are the exact current numbers, so the guard still fails the moment
// either grows.
void main() {
  const String baselinePath = 'test/i18n_hardcoded_baseline.json';
  final Map<String, int> current = ArabicLiteralScanner.scan();

  test('no file gains new hard-coded Arabic strings', () {
    final File baselineFile = File(baselinePath);
    if (!baselineFile.existsSync()) {
      baselineFile.writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert(current),
      );
      return;
    }
    final Map<String, dynamic> raw =
        jsonDecode(baselineFile.readAsStringSync()) as Map<String, dynamic>;
    final Map<String, int> baseline = <String, int>{
      for (final MapEntry<String, dynamic> e in raw.entries) e.key: e.value as int,
    };

    final List<String> regressions = <String>[];
    final Map<String, int> stillOpen = <String, int>{};
    for (final MapEntry<String, int> entry in current.entries) {
      final int allowed = baseline[entry.key] ?? 0;
      if (entry.value > allowed) {
        regressions.add('${entry.key}: ${entry.value} (allowed $allowed)');
      }
      if (entry.value > 0) stillOpen[entry.key] = entry.value;
    }

    expect(
      regressions,
      isEmpty,
      reason: 'New hard-coded Arabic text — take it from lib/l10n/app_ar.arb instead:\n'
          '${regressions.join('\n')}',
    );

    // Progress is reported, not asserted: the test states where the migration is.
    // ignore: avoid_print
    print(
      'i18n: ${stillOpen.length} files still hold '
      '${ArabicLiteralScanner.total(stillOpen)} Arabic literals '
      '(baseline ${ArabicLiteralScanner.total(baseline)}).',
    );
  });

  test('the scanner still catches real Arabic copy, and only copy', () {
    final Directory temp = Directory.systemTemp.createTempSync('i18n_scan');
    addTearDown(() => temp.deleteSync(recursive: true));

    // A screen with a genuine hard-coded Arabic sentence, next to punctuation
    // that must not be mistaken for one.
    File('${temp.path}/screen.dart').writeAsStringSync('''
class Screen extends StatelessWidget {
  Widget build(BuildContext context) {
    const String separator = '، ';
    final String joined = names.join('، ');
    return Text('مرحبا بيك في مطبخك');
  }
}
''');
    // Digits are not letters either: an Arabic-Indic number is not copy.
    File('${temp.path}/numbers.dart').writeAsStringSync(
      "const String n = '٢١';\n",
    );

    final Map<String, int> counts = ArabicLiteralScanner.scan(root: temp.path);

    // The planted sentence is caught: narrowing the range must not blind the
    // guard to the thing it exists for.
    expect(counts['${temp.path}/screen.dart'], 1,
        reason: 'a hard-coded Arabic sentence in display code must still count');
    // Punctuation and digits alone are not copy.
    expect(counts['${temp.path}/numbers.dart'], isNull,
        reason: 'Arabic-Indic digits are numbers, not untranslated copy');
  });
}
