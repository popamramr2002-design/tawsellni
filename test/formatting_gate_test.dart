import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The gate, not the sweep.
///
/// Three defects in one day came from the same shape: a screen formatting a
/// date or a number its own way instead of asking `Dates` or `Numbers`.
/// `MaterialLocalizations.formatShortDate` printed ٢١ in an app that shows 21;
/// `DateFormat(..., Numbers.locale)` printed «Dec» on an Arabic screen; a price
/// card used `toStringAsFixed` and lost the grouping and the digit system.
///
/// Sweeping fixes today. This fails the build the moment the next one is
/// written, which is the only thing that fixes the year.
void main() {
  const String dateOwner = 'lib/core/utils/formatters.dart';
  const String numberOwner = 'lib/core/format/numbers.dart';

  /// `// format-ok: <why>` on the line, or on the line above it. A reason is
  /// required: the point is that someone thought about it, not that the gate
  /// can be silenced with a bare marker.
  final RegExp marker = RegExp(r'format-ok:\s*\S+(\s+\S+){2,}');
  final RegExp materialDate = RegExp(r'format(Short|Medium|Full|Compact|MonthYear|Year)\(');

  test('no screen formats a date or a number on its own', () {
    final List<String> offences = <String>[];

    for (final FileSystemEntity entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final String path = entity.path.replaceAll(r'\', '/');
      final bool display = path.contains('/presentation/') || path.contains('/core/widgets/');
      final List<String> lines = entity.readAsLinesSync();

      for (int i = 0; i < lines.length; i++) {
        final String line = lines[i];
        // A comment is prose about formatting, not formatting.
        if (line.trimLeft().startsWith('//')) continue;
        final List<String> hits = <String>[
          if (path != dateOwner && line.contains('DateFormat(')) 'DateFormat(',
          if (path != numberOwner &&
              (line.contains('NumberFormat(') || line.contains('NumberFormat.')))
            'NumberFormat',
          if (path != dateOwner && materialDate.hasMatch(line)) 'MaterialLocalizations date',
          if (display && line.contains('toStringAsFixed(')) 'toStringAsFixed(',
        ];
        if (hits.isEmpty) continue;
        final String window = i > 0 ? '${lines[i - 1]}\n$line' : line;
        if (marker.hasMatch(window)) continue;
        offences.add('$path:${i + 1} — ${hits.join(', ')} — ${line.trim()}');
      }
    }

    expect(
      offences,
      isEmpty,
      reason: 'Format dates with Dates.* (lib/core/utils/formatters.dart) and numbers with '
          'Numbers.* (lib/core/format/numbers.dart). If a line formats a value that never '
          'reaches a person, mark it `// format-ok: <why>`.',
    );
  });

  test('the gate can see what it guards', () {
    // A scan that silently matches nothing would pass forever.
    expect(File(dateOwner).existsSync(), isTrue);
    expect(File(numberOwner).existsSync(), isTrue);
    expect(Directory('lib/features').existsSync(), isTrue);
    expect(
      Directory('lib/features')
          .listSync(recursive: true)
          .whereType<File>()
          .where((File f) => f.path.endsWith('.dart'))
          .length,
      greaterThan(100),
    );
  });
}
