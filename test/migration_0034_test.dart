import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Phase B — pre-Step 8 performance audit: migration 0034 and the guarantees it
/// has to keep (no duplicate of an existing index, nothing destructive, every
/// index justified by a client query or an RLS column).
String sqlOf(String file) => File('supabase/migrations/$file')
    .readAsStringSync()
    .split('\n')
    .where((String line) => !line.trimLeft().startsWith('--'))
    .join('\n')
    .replaceAll(RegExp(r'\s+'), ' ')
    .toLowerCase();

/// Index names created anywhere in `supabase/migrations`.
Map<String, String> indexOwners() {
  final RegExp pattern = RegExp(
    r'create (?:unique )?index (?:if not exists )?([a-z0-9_]+)',
    caseSensitive: false,
  );
  final Map<String, String> owners = <String, String>{};
  for (final FileSystemEntity entity
      in Directory('supabase/migrations').listSync()) {
    if (entity is! File || !entity.path.endsWith('.sql')) continue;
    final String name = entity.uri.pathSegments.last;
    for (final RegExpMatch match in pattern.allMatches(entity.readAsStringSync())) {
      owners[match.group(1)!] = name;
    }
  }
  return owners;
}

void main() {
  const String file = '0034_performance_indexes.sql';
  final String sql = sqlOf(file);
  final Map<String, String> owners = indexOwners();

  const List<String> added = <String>[
    'idx_trips_captain_accepted',
    'idx_trips_captain_completed',
    'idx_ratings_to_user_created',
    'idx_ratings_from_user',
    'idx_complaints_from_user_created',
    'idx_market_orders_request',
    'idx_vehicles_captain_unique',
  ];

  test('the file exists and follows 0033', () {
    expect(File('supabase/migrations/$file').existsSync(), isTrue);
    // Comment bodies are stripped above, so this counts executable SQL only.
    expect(sql.length, greaterThan(1000));
  });

  test('it adds exactly the audited indexes', () {
    final RegExp created = RegExp(r'create (?:unique )?index if not exists ([a-z0-9_]+)');
    final List<String> names =
        created.allMatches(sql).map((RegExpMatch m) => m.group(1)!).toList();
    // `idx_vehicles_captain_unique` is created through EXECUTE inside its guard
    // but still appears in file order, last.
    expect(names, added);
  });

  test('no index name is defined twice across the migrations', () {
    for (final String name in added) {
      expect(owners[name], file, reason: name);
    }
  });

  test('it never recreates an index owned by 0030 or 0033', () {
    for (final String existing in <String>[
      'requests_status_created_idx',
      'offers_request_id_idx',
      'notifications_user_unread_idx',
      'messages_order_created_perf_idx',
      'ratings_trip_idx',
      'shipments_rider_idx',
      'shipments_status_idx',
      'shipments_carrier_idx',
      'shipment_checkpoints_shipment_idx',
    ]) {
      expect(sql, isNot(contains(existing)), reason: existing);
      expect(owners[existing], isNot(file), reason: existing);
    }
  });

  test('the trips indexes match the captain queries', () {
    expect(
      sql,
      contains('create index if not exists idx_trips_captain_accepted on public.trips (captain_id, accepted_at desc)'),
    );
    expect(
      sql,
      contains('create index if not exists idx_trips_captain_completed on public.trips (captain_id, completed_at desc)'),
    );
  });

  test('the ratings indexes cover both RLS arms and the archive order', () {
    expect(
      sql,
      contains('create index if not exists idx_ratings_to_user_created on public.ratings (to_user, created_at desc)'),
    );
    expect(
      sql,
      contains('create index if not exists idx_ratings_from_user on public.ratings (from_user)'),
    );
  });

  test('support and market get their missing lookups', () {
    expect(
      sql,
      contains('create index if not exists idx_complaints_from_user_created on public.complaints (from_user, created_at desc)'),
    );
    expect(
      sql,
      contains('create index if not exists idx_market_orders_request on public.market_orders (request_id)'),
    );
  });

  test('the vehicles upsert gets a guarded unique index', () {
    expect(sql, contains('idx_vehicles_captain_unique on public.vehicles (captain_id)'));
    expect(sql, contains('group by captain_id having count(*) > 1'));
    expect(sql, contains('raise warning'));
    expect(RegExp(r'create unique index (?!if not exists)').hasMatch(sql), isFalse);
  });

  test('every index is guarded and nothing is destructive', () {
    expect(RegExp(r'create index (?!if not exists)').hasMatch(sql), isFalse);
    for (final String forbidden in <String>[
      'drop index',
      'drop table',
      'drop column',
      'alter table',
      'truncate',
      'delete from',
    ]) {
      expect(sql, isNot(contains(forbidden)), reason: forbidden);
    }
  });

  test('each index carries the structured audit comment', () {
    final String raw = File('supabase/migrations/$file').readAsStringSync();
    expect(RegExp(r'-- INDEX: ').allMatches(raw).length, added.length);
    for (final String field in <String>[
      '-- Table:',
      '-- Columns:',
      '-- Type:',
      '-- Reason:',
      '-- Source:',
      '-- Priority:',
      '-- Impact:',
    ]) {
      expect(raw, contains(field), reason: field);
    }
  });

  test('the file documents the redundant and rejected indexes', () {
    final String raw = File('supabase/migrations/$file').readAsStringSync();
    expect(raw, contains('Documented, deliberately NOT created'));
    expect(raw, contains('messages_order_created_idx'));
    expect(raw, contains('requests_tier_idx'));
    expect(raw, contains('Considered and rejected'));
  });

  test('the bundled APPLY_ALL.sql includes 0034', () {
    final String bundle = File('supabase/APPLY_ALL.sql').readAsStringSync();
    expect(bundle, contains('0034_performance_indexes'));
    expect(bundle, contains("'0034'"));
  });
}
