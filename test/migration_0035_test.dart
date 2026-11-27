import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Structural checks on `0035_grocery_tables.sql`. They cannot prove the SQL
/// runs, only that the file keeps the shape Step 8 depends on: idempotent DDL,
/// RLS on every table, indexed query paths, guarded realtime and the seed the
/// demo repository mirrors.
void main() {
  final File file = File('supabase/migrations/0035_grocery_tables.sql');

  String sqlOf(String raw) => raw
      .split('\n')
      .where((String line) => !line.trimLeft().startsWith('--'))
      .join('\n')
      .replaceAll(RegExp(r'\s+'), ' ')
      .toLowerCase();

  late String sql;

  setUpAll(() {
    expect(file.existsSync(), isTrue, reason: 'migration 0035 must exist');
    sql = sqlOf(file.readAsStringSync());
  });

  test('creates the three grocery tables idempotently', () {
    expect(sql, contains('create table if not exists public.grocery_categories'));
    expect(sql, contains('create table if not exists public.grocery_products'));
    expect(sql, contains('create table if not exists public.grocery_orders'));
  });

  test('enables row level security on every grocery table', () {
    for (final String table in <String>[
      'grocery_categories',
      'grocery_products',
      'grocery_orders',
    ]) {
      expect(sql, contains('alter table public.$table enable row level security'));
    }
  });

  test('orders are scoped to their owner, admins aside', () {
    expect(sql, contains('user_id = auth.uid() or is_admin()'));
    expect(sql, contains('with check (user_id = auth.uid())'));
  });

  test('creates the four documented indexes with if not exists', () {
    for (final String index in <String>[
      'idx_grocery_products_category_active',
      'idx_grocery_products_name_trgm',
      'idx_grocery_orders_user_created',
      'idx_grocery_orders_status',
    ]) {
      expect(sql, contains('create index if not exists $index'));
    }
    expect(sql, contains('using gin (name_ar gin_trgm_ops)'));
  });

  test('seeds six categories and twenty products without duplicating', () {
    expect(sql, contains('on conflict (slug) do nothing'));
    expect(sql, contains('on conflict (sku) do nothing'));
    expect(RegExp(r"\('fresh',\s*'gr-").allMatches(sql).length, 4);
    expect(sql, contains("('pantry', 'gr-sugar'"));
  });

  test('adds grocery_orders to the realtime publication behind a guard', () {
    expect(sql, contains("pubname = 'supabase_realtime'"));
    expect(
      sql,
      contains('alter publication supabase_realtime add table public.grocery_orders'),
    );
  });

  test('never drops, truncates or disables anything', () {
    for (final String forbidden in <String>[
      'drop table',
      'truncate',
      'disable row level security',
      'drop column',
    ]) {
      expect(sql.contains(forbidden), isFalse, reason: '0035 must not contain "$forbidden"');
    }
  });

  test('is bundled into APPLY_ALL.sql', () {
    final String bundle = File('supabase/APPLY_ALL.sql').readAsStringSync();
    expect(bundle, contains('grocery_categories'));
    expect(bundle, contains("'0035'"));
  });
}
