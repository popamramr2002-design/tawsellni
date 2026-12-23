import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/theme/app_text_styles.dart';
import 'package:tawsellni/core/theme/fonts.dart';

/// Guards the two ways the typography broke once already:
///
///   1. a style asked for a family the build does not ship, so it painted tofu;
///   2. a family was declared in `pubspec.yaml` but the file behind it was not
///      a font, so the declaration silently did nothing.
void main() {
  test('no style asks for a family this build does not ship', () {
    // The rule used to be "nothing asks for Cairo", because the Cairo files that
    // shipped once were not fonts and painted tofu. Cairo is the default face
    // now, so the rule is the general one: a literal family name must be one the
    // build actually bundles.
    final RegExp literal = RegExp(r"fontFamily:\s*'([^']+)'");
    final List<String> offenders = <String>[];
    for (final FileSystemEntity entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      for (final RegExpMatch match in literal.allMatches(entity.readAsStringSync())) {
        final String family = match.group(1)!;
        if (!AppFonts.isBundled(family)) offenders.add('${entity.path}: $family');
      }
    }
    expect(offenders, isEmpty,
        reason: 'Only bundled families may be named; the default lives in '
            'AppFonts.defaultFamily: $offenders');
  });

  test('the app paints the family the registry names', () {
    expect(AppTextStyles.fontFamily, AppFonts.defaultFamily);
    expect(AppFonts.defaultFamily, 'Cairo');
    expect(AppFonts.isBundled('Cairo'), isTrue);
    expect(AppFonts.isBundled('Tajawal'), isTrue);
  });

  test('every bundled family is declared in pubspec', () {
    final String pubspec = File('pubspec.yaml').readAsStringSync();
    for (final AppFontOption option in AppFonts.available) {
      if (!option.bundled) continue;
      expect(pubspec.contains('family: ${option.family}'), isTrue,
          reason: '${option.family} is offered as bundled but not declared in pubspec.yaml');
    }
  });

  test('every declared font file is a real font', () {
    final String pubspec = File('pubspec.yaml').readAsStringSync();
    final RegExp asset = RegExp(r'asset:\s*(\S+\.(?:ttf|otf))');
    final List<String> paths = asset.allMatches(pubspec).map((RegExpMatch m) => m.group(1)!).toList();
    expect(paths, isNotEmpty);
    for (final String path in paths) {
      final File file = File(path);
      expect(file.existsSync(), isTrue, reason: 'missing font asset $path');
      final List<int> head = file.openSync().readSync(4);
      final int tag = (head[0] << 24) | (head[1] << 16) | (head[2] << 8) | head[3];
      final bool isSfnt = tag == 0x00010000 || tag == 0x4F54544F || tag == 0x74727565;
      expect(isSfnt, isTrue, reason: '$path is not a TrueType/OpenType file');
    }
  });
}
