import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/format/numbers.dart';

/// Every character the app can print as a number must exist in the font that
/// prints it.
///
/// This exists because of a real defect: the app printed `١٠٠٫٠٠` and people read
/// it as `١٠٠١٠٠`. The Arabic decimal separator (U+066B) was correct in the
/// string and **absent from Tajawal**, so the glyph came from a fallback font
/// and looked like a digit. Nothing in the code was wrong and nothing caught it.
///
/// The characters are taken from the formatter's own output rather than from a
/// list someone maintains here, so a new separator, currency mark or digit set
/// is covered the moment it is emitted — and a font swap fails this test instead
/// of shipping.
void main() {
  final Map<String, Set<int>> coverage = <String, Set<int>>{
    'Tajawal-Regular': _cmap('assets/fonts/Tajawal-Regular.ttf'),
    'Tajawal-ExtraBold': _cmap('assets/fonts/Tajawal-ExtraBold.ttf'),
  };

  // Values chosen to reach every branch the formatter has: zero, a fraction
  // below one, a single digit, three digits, the first grouped number, a
  // grouped value with decimals, a negative, a very large value, and the money
  // string with its currency mark.
  const List<num> values = <num>[0, 0.5, 1, 999, 1000, 12500.75, -45.5, 987654321.5];

  for (final NumeralSystem system in NumeralSystem.values) {
    test('every character the ${system.code} formatter emits exists in the bundled fonts', () {
      Numbers.setSystem(system);
      final StringBuffer output = StringBuffer();
      for (final num value in values) {
        output
          ..write(Numbers.money(value))
          ..write(Numbers.money(value, compact: true))
          ..write(Numbers.number(value))
          ..write(Numbers.number(value, decimals: 2))
          ..write(Numbers.distance(value, unit: 'كم'))
          ..write(Numbers.percent(value, decimals: 1, sign: '٪'))
          ..write(Numbers.count(value));
      }
      final Set<int> emitted = output.toString().runes.toSet();
      for (final MapEntry<String, Set<int>> font in coverage.entries) {
        final List<int> missing =
            emitted.where((int rune) => !font.value.contains(rune)).toList()..sort();
        expect(
          missing,
          isEmpty,
          reason: '${font.key} has no glyph for: '
              '${missing.map(_describe).join(', ')}',
        );
      }
    });
  }

  tearDown(() => Numbers.setSystem(NumeralSystem.latin));

  test('the balance at its largest size prints a dot, not U+066B', () {
    // The wallet prints the balance at 34px in Tajawal ExtraBold, weight 800.
    // Whatever the numeral system, the separator must be a character the font
    // actually draws.
    for (final NumeralSystem system in NumeralSystem.values) {
      Numbers.setSystem(system);
      final String balance = Numbers.money(100.00);
      expect(balance.contains('\u066B'), isFalse,
          reason: 'U+066B is not in Tajawal, so it renders as a fallback stroke');
      for (final int rune in balance.runes) {
        expect(coverage['Tajawal-ExtraBold']!.contains(rune), isTrue,
            reason: 'balance prints ${_describe(rune)}, which the font cannot draw');
      }
    }
    Numbers.setSystem(NumeralSystem.latin);
  });
}

String _describe(int rune) => 'U+${rune.toRadixString(16).toUpperCase().padLeft(4, '0')}';

/// Reads a TrueType font's `cmap` and returns every codepoint it can draw.
///
/// Format 4 and format 12 subtables are what these fonts carry; anything else is
/// ignored rather than guessed at.
Set<int> _cmap(String path) {
  final Uint8List bytes = File(path).readAsBytesSync();
  final ByteData data = ByteData.sublistView(bytes);
  final int numTables = data.getUint16(4);
  int? cmapOffset;
  for (int i = 0; i < numTables; i++) {
    final int record = 12 + i * 16;
    final String tag = String.fromCharCodes(bytes.sublist(record, record + 4));
    if (tag == 'cmap') {
      cmapOffset = data.getUint32(record + 8);
      break;
    }
  }
  if (cmapOffset == null) {
    fail('$path has no cmap table');
  }
  final int subtableCount = data.getUint16(cmapOffset + 2);
  final Set<int> covered = <int>{};
  for (int i = 0; i < subtableCount; i++) {
    final int record = cmapOffset + 4 + i * 8;
    final int offset = cmapOffset + data.getUint32(record + 4);
    final int format = data.getUint16(offset);
    if (format == 4) {
      covered.addAll(_format4(data, offset));
    } else if (format == 12) {
      covered.addAll(_format12(data, offset));
    }
  }
  return covered;
}

Set<int> _format4(ByteData data, int offset) {
  final Set<int> covered = <int>{};
  final int segX2 = data.getUint16(offset + 6);
  final int endBase = offset + 14;
  final int startBase = endBase + segX2 + 2;
  final int deltaBase = startBase + segX2;
  final int rangeBase = deltaBase + segX2;
  for (int i = 0; i < segX2 ~/ 2; i++) {
    final int end = data.getUint16(endBase + i * 2);
    final int start = data.getUint16(startBase + i * 2);
    if (start > end) continue;
    for (int c = start; c <= end && c != 0xFFFF; c++) {
      covered.add(c);
    }
  }
  // Range offsets only matter for the glyph index, not for coverage.
  return covered;
}

Set<int> _format12(ByteData data, int offset) {
  final Set<int> covered = <int>{};
  final int groups = data.getUint32(offset + 12);
  for (int i = 0; i < groups; i++) {
    final int group = offset + 16 + i * 12;
    final int start = data.getUint32(group);
    final int end = data.getUint32(group + 4);
    for (int c = start; c <= end; c++) {
      covered.add(c);
    }
  }
  return covered;
}
