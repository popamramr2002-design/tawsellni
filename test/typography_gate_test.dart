import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/theme/app_text_styles.dart';

/// The gate on the type scale, not a sweep of it.
///
/// The owner's complaint was that the font is not clear: everything at one
/// weight, one colour, near-identical sizes, and captions at 11 where the dot on
/// a «خ» disappears and «المطبخ» reads as «المطبع» in a 390 capture. That last
/// one is measurable, so it is measured here.
///
/// Three rules, all of them build failures:
///
/// 1. Nothing renders below 12. Not a caption, not a badge, not a map label.
/// 2. The scale is four steps and a floor: 24 / 20 / 16 / 13 / 12, with titles
///    at 700, body at 500 and notes at 400.
/// 3. A screen does not carry its own font size or weight. The theme owns them;
///    a new literal is how the scale drifted the first time.
void main() {
  const String owner = 'lib/core/theme/app_text_styles.dart';
  const String baselinePath = 'test/typography_baseline.json';

  Iterable<File> dartFiles() => Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((File file) => file.path.endsWith('.dart'));

  String normalise(String path) => path.replaceAll(r'\', '/');

  test('no font size below 12 is painted anywhere', () {
    final RegExp literal = RegExp(r'fontSize:\s*([0-9]+(?:\.[0-9]+)?)');
    final List<String> offences = <String>[];

    for (final File file in dartFiles()) {
      final List<String> lines = file.readAsLinesSync();
      for (int i = 0; i < lines.length; i++) {
        final String line = lines[i];
        if (line.trimLeft().startsWith('//')) continue;
        for (final RegExpMatch match in literal.allMatches(line)) {
          final double size = double.parse(match.group(1)!);
          if (size < AppTextStyles.minSize) {
            offences.add('${normalise(file.path)}:${i + 1} — $size — ${line.trim()}');
          }
        }
      }
    }

    expect(
      offences,
      isEmpty,
      reason: 'Arabic below ${AppTextStyles.minSize} loses its dots at phone size.\n'
          '${offences.join('\n')}',
    );
  });

  test('the scale is 24 / 20 / 16 / 13 and a 12 floor', () {
    expect(AppTextStyles.h1().fontSize, 24);
    expect(AppTextStyles.h2().fontSize, 20);
    expect(AppTextStyles.h3().fontSize, 16);
    expect(AppTextStyles.h4().fontSize, 13);
    expect(AppTextStyles.body13().fontSize, 13);
    // Captions and chips: 12, the floor, not 11.
    expect(AppTextStyles.caption11().fontSize, 12);
    expect(AppTextStyles.micro9().fontSize, 12);
    expect(AppTextStyles.minSize, 12);
  });

  test('titles are 700, body is 500, notes are 400', () {
    for (final TextStyle style in <TextStyle>[
      AppTextStyles.h1(),
      AppTextStyles.h2(),
      AppTextStyles.h3(),
      AppTextStyles.h4(),
      AppTextStyles.display32(),
    ]) {
      expect(style.fontWeight, FontWeight.w700, reason: '${style.fontSize} title');
    }
    expect(AppTextStyles.body13().fontWeight, FontWeight.w500);
    expect(AppTextStyles.caption11().fontWeight, FontWeight.w400);
  });

  test('the three text steps are three different colours', () {
    // A title, the copy under it and a note: three steps, and each one is a real
    // distance from the next rather than three names for one colour.
    final TextStyle title = AppTextStyles.h3();
    final TextStyle body = AppTextStyles.body13();
    final TextStyle note = AppTextStyles.caption11();
    expect(title.color, isNot(equals(body.color)));
    expect(body.color, isNot(equals(note.color)));
    expect(title.color, isNot(equals(note.color)));
  });

  test('no screen carries its own font size or weight', () {
    final Map<String, dynamic> baseline =
        jsonDecode(File(baselinePath).readAsStringSync()) as Map<String, dynamic>;
    final Map<String, int> counts = <String, int>{};
    final RegExp literal = RegExp(r'fontSize:|fontWeight:');

    for (final File file in dartFiles()) {
      final String path = normalise(file.path);
      if (path == owner) continue;
      int count = 0;
      for (final String line in file.readAsLinesSync()) {
        if (line.trimLeft().startsWith('//')) continue;
        count += literal.allMatches(line).length;
      }
      if (count > 0) counts[path] = count;
    }

    final List<String> grown = <String>[];
    for (final MapEntry<String, int> entry in counts.entries) {
      final int allowed = (baseline[entry.key] as num?)?.toInt() ?? 0;
      if (entry.value > allowed) {
        grown.add('${entry.key}: ${entry.value} (baseline $allowed)');
      }
    }

    expect(
      grown,
      isEmpty,
      reason: 'The theme owns the type scale. A screen that needs a size or a '
          'weight should use AppTextStyles, and if the scale is missing a step '
          'the step belongs in $owner.\n${grown.join('\n')}',
    );
  });

  // ── The receipt's own gate ────────────────────────────────────────────────
  // The owner looked at the receipt and said «حافظ على تناسق الخطوط لان فى خطوط
  // واضحة وخطوط لا»: some text on the page was resolving to a system font and
  // some was not. A font that arrives by fallback is a different shape and a
  // different weight, which is exactly what he saw. Two rules keep it fixed, and
  // both are source rules so they hold for a line nobody has written yet:
  //
  //   1. Every style on the receipt comes from the scale. `AppTextStyles` sets
  //      the family on every step, so a `TextStyle(` built on the screen is a
  //      style with no family — the fallback that started this.
  //   2. Every number on the receipt goes through `Numbers`. `toStringAsFixed`
  //      prints Latin digits whatever the app's numeral system is, so a page
  //      that uses it prints two numeral systems at once.
  test('the receipt takes every style from the scale and every number from Numbers',
      () {
    const String receipt =
        'lib/features/kitchens/presentation/kitchen_receipt_screen.dart';
    final List<String> lines = File(receipt).readAsLinesSync();
    final List<String> offences = <String>[];
    final RegExp ownStyle = RegExp(r'TextStyle\s*\(');
    final RegExp ownNumber = RegExp(r'toStringAsFixed\s*\(|toString\(\)\s*[,)]');
    final RegExp fallback = RegExp(r'fontFamilyFallback|fontFamily:');

    for (int i = 0; i < lines.length; i++) {
      final String line = lines[i];
      if (line.trimLeft().startsWith('//')) continue;
      if (ownStyle.hasMatch(line)) {
        offences.add('$receipt:${i + 1} builds a TextStyle instead of using AppTextStyles');
      }
      if (ownNumber.hasMatch(line)) {
        offences.add('$receipt:${i + 1} formats a number itself instead of using Numbers');
      }
      if (fallback.hasMatch(line)) {
        offences.add('$receipt:${i + 1} names a font family; the scale owns it');
      }
    }

    expect(
      offences,
      isEmpty,
      reason: 'The receipt prints one family and one numeral system:\n'
          '${offences.join('\n')}',
    );
  });
}
