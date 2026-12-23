import 'dart:io';

/// Counts user-visible Arabic string literals that are **not** coming from the
/// ARB files. Used by `test/i18n_hardcoded_guard_test.dart` to stop the number
/// from growing while the remaining screens are migrated screen by screen.
///
/// Rules — kept deliberately simple so the number is explainable:
///   * only lines that are not comments (`//`, `///`) are scanned;
///   * only single- or double-quoted literals on one line are considered;
///   * a literal counts when it contains at least one Arabic letter;
///   * `.arb` files, tests and generated code are skipped by the caller.
class ArabicLiteralScanner {
  const ArabicLiteralScanner._();

  static final RegExp _literal =
      RegExp(r''''([^'
]*)'|"([^"
]*)"''');

  static bool _isComment(String trimmed) =>
      trimmed.startsWith('//') || trimmed.startsWith('*');

  /// Arabic **letters**, not the whole block.
  ///
  /// The block also holds punctuation — «،» U+060C, «؛» U+061B, «؟» U+061F — and
  /// Arabic-Indic digits. A literal made only of those is not copy: `'، '` is a
  /// separator in a date pattern and a join, and counting it as untranslated
  /// text is how a formatter that correctly keeps punctuation out of the ARB
  /// gets flagged as hard-coded Arabic.
  static bool _hasArabic(String text) =>
      RegExp(r'[\u0621-\u064A]').hasMatch(text);

  /// Path → number of Arabic literals in that file.
  static Map<String, int> scan({String root = 'lib'}) {
    final Map<String, int> counts = <String, int>{};
    final List<File> files = Directory(root)
        .listSync(recursive: true)
        .whereType<File>()
        .where((File f) => f.path.endsWith('.dart'))
        .toList()
      ..sort((File a, File b) => a.path.compareTo(b.path));
    for (final File file in files) {
      // Generated from the ARB — its Arabic is the translation, not a stray literal.
      if (file.readAsLinesSync().take(2).any((String l) => l.contains('GENERATED'))) {
        continue;
      }
      int count = 0;
      for (final String line in file.readAsLinesSync()) {
        final String trimmed = line.trimLeft();
        if (_isComment(trimmed)) continue;
        for (final RegExpMatch match in _literal.allMatches(line)) {
          final String text = match.group(1) ?? match.group(2) ?? '';
          if (_hasArabic(text)) count++;
        }
      }
      if (count > 0) counts[file.path.replaceAll('\\', '/')] = count;
    }
    return counts;
  }

  static int total(Map<String, int> counts) =>
      counts.values.fold(0, (int sum, int value) => sum + value);
}
