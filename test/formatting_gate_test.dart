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
/// The lines that make up the statement the hit on line [i] belongs to.
///
/// `dart format` reflows a call across lines. A marker written at the end of a
/// call it reflowed then lands two or three lines below the token it excuses,
/// and a gate that reads only the line above reports a brand-new violation on a
/// line nobody touched — which is how a gate teaches people to work around it.
/// So the window is the statement: back while the lines before the hit leave a
/// bracket open, forward until the brackets balance.
///
/// Capped at a dozen lines each way: a marker excuses a call, not a file.
List<String> statementWindow(List<String> lines, int i) {
  int balance(String line) {
    int depth = 0;
    for (final int unit in line.codeUnits) {
      if (unit == 0x28 || unit == 0x5B || unit == 0x7B) depth++; // ( [ {
      if (unit == 0x29 || unit == 0x5D || unit == 0x7D) depth--; // ) ] }
    }
    return depth;
  }

  int start = i;
  while (start > 0 && i - start < 12) {
    int depth = 0;
    for (int j = start - 1; j <= i; j++) {
      depth += balance(lines[j]);
    }
    if (depth <= 0) break;
    start--;
  }

  int end = i;
  int depth = 0;
  for (int j = start; j <= i; j++) {
    depth += balance(lines[j]);
  }
  while (depth > 0 && end + 1 < lines.length && end - start < 24) {
    end++;
    depth += balance(lines[end]);
  }
  return lines.sublist(start, end + 1);
}

void main() {
  const String dateOwner = 'lib/core/utils/formatters.dart';
  const String numberOwner = 'lib/core/format/numbers.dart';

  /// `// format-ok: <why>` on the call's own statement, or on the line above it.
  /// A reason is required: the point is that someone thought about it, not that
  /// the gate can be silenced with a bare marker.
  final RegExp marker = RegExp(r'format-ok:\s*\S+(\s+\S+){2,}');
  final RegExp materialDate =
      RegExp(r'format(Short|Medium|Full|Compact|MonthYear|Year)\(');

  test('no screen formats a date or a number on its own', () {
    final List<String> offences = <String>[];

    for (final FileSystemEntity entity
        in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final String path = entity.path.replaceAll(r'\', '/');
      final bool display =
          path.contains('/presentation/') || path.contains('/core/widgets/');
      final List<String> lines = entity.readAsLinesSync();

      for (int i = 0; i < lines.length; i++) {
        final String line = lines[i];
        // A comment is prose about formatting, not formatting.
        if (line.trimLeft().startsWith('//')) continue;
        final List<String> hits = <String>[
          if (path != dateOwner && line.contains('DateFormat(')) 'DateFormat(',
          if (path != numberOwner &&
              (line.contains('NumberFormat(') ||
                  line.contains('NumberFormat.')))
            'NumberFormat',
          if (path != dateOwner && materialDate.hasMatch(line))
            'MaterialLocalizations date',
          if (display && line.contains('toStringAsFixed(')) 'toStringAsFixed(',
        ];
        if (hits.isEmpty) continue;
        final List<String> statement = statementWindow(lines, i);
        final String window = <String>[
          if (i > 0) lines[i - 1],
          ...statement,
        ].join('\n');
        if (marker.hasMatch(window)) continue;
        offences.add('$path:${i + 1} — ${hits.join(', ')} — ${line.trim()}');
      }
    }

    expect(
      offences,
      isEmpty,
      reason:
          'Format dates with Dates.* (lib/core/utils/formatters.dart) and numbers with '
          'Numbers.* (lib/core/format/numbers.dart). If a line formats a value that never '
          'reaches a person, mark it `// format-ok: <why>`.',
    );
  });

  test('a marker at the end of a reflowed call is still seen', () {
    // The exact shape that bit us: `dart format` split the call, the marker
    // ended up four lines below the `toStringAsFixed(` it excuses, and the gate
    // reported a violation on a line nobody had touched.
    final List<String> lines = <String>[
      '      text: draft == null',
      "          ? ''",
      '          : draft.price.toStringAsFixed(draft.price ==',
      '                  draft.price.roundToDouble()',
      '              ? 0',
      '              : 2), // format-ok: an editable price field, parseable',
      '    );',
    ];
    expect(statementWindow(lines, 2).join('\n'), contains('format-ok:'));
    // And it does not reach past the statement it belongs to.
    final List<String> two = <String>[
      'final double a = price.toStringAsFixed(2);',
      'final double b = 1;',
      '// format-ok: a comment about something else entirely',
    ];
    expect(statementWindow(two, 0).join('\n'), isNot(contains('format-ok:')));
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
