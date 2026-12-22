import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Every insert into `services` or `service_types` names every NOT NULL column
/// that has no default.
///
/// This exists because one did not. `services.name_en` is NOT NULL with no
/// default, the 20270107 seed left it out, and the whole migration rolled back
/// on 23502 against the live project — after passing every test here, because
/// the tests read the SQL and the SQL was wrong. The same audit then found
/// `service_types.service_id` (NOT NULL since 0032) missing from the kitchen
/// delivery seed.
///
/// So the rule is mechanical now: read each table's definition out of the
/// migrations that create and alter it, take the columns that are NOT NULL with
/// no DEFAULT, and require every insert anywhere in `supabase/migrations` to
/// name each one.
void main() {
  final Directory migrations = Directory('supabase/migrations');
  final List<File> allFiles = migrations
      .listSync()
      .whereType<File>()
      .where((File file) => file.path.endsWith('.sql'))
      .toList(growable: false)
    ..sort((File a, File b) => a.path.compareTo(b.path));

  // The schema is read from every migration, because `service_id` is added in
  // 0032 and created nowhere near the kitchens work. The inserts are checked
  // only in the kitchens migrations: the seeds written before 20270107 were
  // valid when written, and holding them to a later column would fail on
  // history rather than on a bug.
  final List<File> kitchenFiles = allFiles
      .where((File file) =>
          file.uri.pathSegments.last.compareTo('20270107') >= 0)
      .toList(growable: false);

  /// Columns of [table] that must be supplied, read from the migrations.
  Set<String> requiredColumns(String table) {
    final Set<String> required = <String>{};
    for (final File file in allFiles) {
      final String source = file.readAsStringSync();
      final RegExpMatch? create = RegExp(
        'create table (?:if not exists )?(?:public\\.)?$table \\((.*?)\\n\\);',
        dotAll: true,
      ).firstMatch(source);
      if (create != null) {
        for (final String line in create.group(1)!.split('\n')) {
          final String text = line.trim();
          if (!text.contains(' not null') || text.contains(' default ')) continue;
          final RegExpMatch? name = RegExp(r'^([a-z_]+) ').firstMatch(text);
          if (name != null) required.add(name.group(1)!);
        }
      }
      // A later migration that only *alters* the table still has to be read:
      // skipping those files is how this test first missed `service_id`.
      for (final RegExpMatch alter in RegExp(
        'alter table (?:public\\.)?$table\\s+alter column ([a-z_]+) set not null',
      ).allMatches(source)) {
        required.add(alter.group(1)!);
      }
    }
    return required;
  }

  /// The column list of every `insert into public.<table>` in the migrations.
  List<Set<String>> insertColumns(String table) {
    final List<Set<String>> found = <Set<String>>[];
    final RegExp insert = RegExp(
      'insert into (?:public\\.)?$table\\s*\\(([^)]*)\\)',
      caseSensitive: false,
    );
    for (final File file in kitchenFiles) {
      for (final RegExpMatch match in insert.allMatches(file.readAsStringSync())) {
        found.add(
          match
              .group(1)!
              .split(',')
              .map((String column) => column.trim())
              .where((String column) => column.isNotEmpty)
              .toSet(),
        );
      }
    }
    return found;
  }

  group('services', () {
    test('every insert names every required column', () {
      final Set<String> required = requiredColumns('services');
      expect(required, contains('name_en'), reason: 'the failure that started this');
      final List<Set<String>> inserts = insertColumns('services');
      expect(inserts, isNotEmpty);
      for (final Set<String> columns in inserts) {
        expect(columns, containsAll(required));
      }
    });
  });

  group('service_types', () {
    test('every insert names every required column', () {
      final Set<String> required = requiredColumns('service_types');
      expect(required, containsAll(<String>['code', 'name', 'service_id']));
      final List<Set<String>> inserts = insertColumns('service_types');
      expect(inserts, isNotEmpty);
      for (final Set<String> columns in inserts) {
        expect(columns, containsAll(required));
      }
    });
  });
}
