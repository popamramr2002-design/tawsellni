import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// A class name or a fare written in the app is a second source of truth, and it
/// drifts the first time the admin renames a class or prices one. The booking
/// screen reads both from the panel — `vehicle_types.name_ar` for the name and
/// `service_vehicle_types` for the fare — so nothing in the ride feature should
/// carry either. These checks fail the build and name the file and the line.
void main() {
  test('the ride feature holds no vehicle class name', () {
    const List<String> labels = <String>[
      'توك توك',
      'ملاكي',
      'موتوسيكل',
      'أتوبيس',
      'تروسيكل',
      'ربع نقل',
      'نصف نقل',
    ];
    final List<String> hits = <String>[];
    for (final FileSystemEntity entity
        in Directory('lib/features/rides').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final List<String> lines = entity.readAsLinesSync();
      for (int i = 0; i < lines.length; i++) {
        for (final String label in labels) {
          if (lines[i].contains(label)) hits.add('${entity.path}:${i + 1}  $label');
        }
      }
    }
    expect(
      hits,
      isEmpty,
      reason: 'A class name comes from `vehicle_types.name_ar`, not from the '
          'app. Replace these with the panel value:\n${hits.join('\n')}',
    );
  });

  test('the ride card carries no fare written in the app', () {
    final List<String> hits = <String>[];
    for (final FileSystemEntity entity
        in Directory('lib/features/rides').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final List<String> lines = entity.readAsLinesSync();
      for (int i = 0; i < lines.length; i++) {
        // `baseFare: 12` or `perKm: 6.5` — a price typed into the source. A
        // zero is not a price: it is the "no fare on the card yet" the resolver
        // fills in, so it is allowed and anything above it is not.
        if (RegExp(r'(baseFare|perKm|minFare)\s*:\s*[1-9]').hasMatch(lines[i])) {
          hits.add('${entity.path}:${i + 1}  ${lines[i].trim()}');
        }
      }
    }
    expect(
      hits,
      isEmpty,
      reason: 'A fare comes from that class\'s row in `service_vehicle_types`, '
          'not from the app:\n${hits.join('\n')}',
    );
  });
}
