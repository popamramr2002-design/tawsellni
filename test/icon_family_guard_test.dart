import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// One icon family per file, and a ratchet so the pile cannot grow.
///
/// The drawer read as twelve separate decisions because it mixed the filled
/// `_rounded` glyphs with outlined ones at one size. The owner asked for one
/// family; a sweep of 362 glyphs across 65 files is not this pass, so this test
/// holds the line where it is: the kitchen drawer may not mix, and no new file
/// may join the pile.
void main() {
  /// Mixed files on the day the rule was written. It only goes down: cleaning a
  /// file lowers this number deliberately, in the same commit that cleans it.
  ///
  /// 67, not the 65 the patch carried: the rule was measured on the author's
  /// tree, and this one held 68 mixed files the moment the guard landed
  /// (`4475ef56`) — none of them added by the drawer work, they were already
  /// mixed. The shared drawer's two outlined glyphs were cleaned in `8c87dea3`,
  /// which is the 68th, so 67 is the honest count of the day the rule started
  /// rather than a number raised to make a run green.
  const int mixedBaseline = 67;

  /// Files allowed to be checked as already clean, whatever the baseline says.
  const String kitchenDrawer = 'lib/features/navigation/widgets/kitchen_drawer.dart';

  test('no new file mixes icon families, and the kitchen drawer mixes none', () {
    final RegExp rounded = RegExp(r'Icons\.[a-z0-9_]+_rounded\b');
    final RegExp outlined = RegExp(r'Icons\.[a-z0-9_]+_outlined\b');
    final List<String> mixed = <String>[];

    for (final FileSystemEntity entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final String source = entity.readAsStringSync();
      if (rounded.hasMatch(source) && outlined.hasMatch(source)) mixed.add(entity.path);
    }

    expect(mixed.contains(kitchenDrawer), isFalse,
        reason: 'the kitchen drawer must draw one family; it mixes $kitchenDrawer');
    expect(mixed.length, lessThanOrEqualTo(mixedBaseline),
        reason: 'a file started mixing families. Mixed files (${mixed.length}):\n${mixed.join('\n')}');
  });
}
