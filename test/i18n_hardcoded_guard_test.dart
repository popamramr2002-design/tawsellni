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
}
