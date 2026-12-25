import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The design system's teeth.
///
/// Tonight's two defects were the same disease: a number typed by hand. A grid
/// delegate said 214 and two cards filled the screen; a form said "danger" for a
/// notice and told a man he was wrong on a form he had just opened. A token file
/// alone does not stop that — a token file nobody can violate does.
///
/// So this test counts the ways a screen can still hard-code a value, per file
/// per kind, against `test/design_baseline.json`. **The baseline only shrinks**:
///
///   * a count above its baseline fails — the usual rule;
///   * a count below its baseline fails too, until the baseline is lowered,
///     because headroom is a permission to grow back;
///   * an entry may not disappear while its count is above zero, which closes
///     the loophole where renaming a file clears its debt.
///
/// Regenerate deliberately with: `DESIGN_BASELINE=update flutter test test/design_guard_test.dart`
void main() {
  final File baselineFile = File('test/design_baseline.json');

  test('no screen hard-codes a value the tokens already name', () {
    final Map<String, Map<String, int>> counted = _count();
    final Map<String, dynamic> raw =
        jsonDecode(baselineFile.readAsStringSync()) as Map<String, dynamic>;
    final Map<String, Map<String, int>> baseline = <String, Map<String, int>>{
      for (final MapEntry<String, dynamic> e in raw.entries)
        e.key: <String, int>{
          for (final MapEntry<String, dynamic> k in (e.value as Map<String, dynamic>).entries)
            k.key: (k.value as num).toInt(),
        },
    };

    if (Platform.environment['DESIGN_BASELINE'] == 'update') {
      baselineFile.writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert(<String, dynamic>{
          for (final MapEntry<String, Map<String, int>> e in counted.entries)
            e.key: e.value,
        }),
      );
      return;
    }

    final List<String> grown = <String>[];
    final List<String> slack = <String>[];
    final List<String> vanished = <String>[];

    for (final MapEntry<String, Map<String, int>> file in counted.entries) {
      final Map<String, int>? allowed = baseline[file.key];
      for (final MapEntry<String, int> kind in file.value.entries) {
        final int was = allowed?[kind.key] ?? 0;
        if (kind.value > was) grown.add('${file.key} ${kind.key}: ${kind.value} > $was');
        if (kind.value < was) slack.add('${file.key} ${kind.key}: ${kind.value} < $was — lower the baseline');
      }
    }
    for (final MapEntry<String, Map<String, int>> file in baseline.entries) {
      if (counted.containsKey(file.key)) continue;
      for (final MapEntry<String, int> kind in file.value.entries) {
        if (kind.value > 0) vanished.add('${file.key} ${kind.key}: entry gone while ${kind.value} remained');
      }
    }

    expect(grown, isEmpty, reason: 'A screen hard-coded a value the tokens name. Use the token.');
    expect(slack, isEmpty, reason: 'Fewer raw values than the baseline allows: lower it, do not bank the room.');
    expect(vanished, isEmpty, reason: 'A baseline entry cannot disappear while its count is above zero.');
  });
}

/// What can still be written by hand, and where.
Map<String, Map<String, int>> _count() {
  const Map<String, String> kinds = <String, String>{
    'space': r'(EdgeInsets\.(all|symmetric|only|fromLTRB)\([^)]*\d|SizedBox\((height|width):\s*\d)',
    'radius': r'BorderRadius\.circular\(\s*\d',
    'colour': r'Color\(0x',
    'type': r'(fontSize|fontWeight):',
    'textField': r'(^|[^A-Za-z])TextField\(',
    'dropdown': r'(DropdownButton|DropdownMenu|PopupMenuButton)',
    'button': r'(FilledButton|OutlinedButton|TextButton)\(',
    'sheet': r'showModalBottomSheet',
  };
  final Map<String, Map<String, int>> result = <String, Map<String, int>>{};
  for (final FileSystemEntity entity in Directory('lib/features').listSync(recursive: true)) {
    if (entity is! File || !entity.path.endsWith('.dart')) continue;
    if (!entity.path.contains('/presentation/')) continue;
    final String path = entity.path.replaceAll(r'\', '/');
    final List<String> lines = entity.readAsLinesSync();
    final Map<String, int> counts = <String, int>{};
    for (final MapEntry<String, String> kind in kinds.entries) {
      final RegExp pattern = RegExp(kind.value);
      int n = 0;
      for (final String line in lines) {
        if (line.trimLeft().startsWith('//')) continue;
        n += pattern.allMatches(line).length;
      }
      if (n > 0) counts[kind.key] = n;
    }
    if (counts.isNotEmpty) result[path] = counts;
  }
  return result;
}
