import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Phase A — Step 4: the debt migration (0031).
String sqlOf0031() => File('supabase/migrations/0031_safety_debt.sql')
    .readAsStringSync()
    .split('\n')
    .where((String line) => !line.trimLeft().startsWith('--'))
    .join('\n')
    .replaceAll(RegExp(r'\s+'), ' ')
    .toLowerCase();

void main() {
  test('the file exists and follows 0030', () {
    expect(File('supabase/migrations/0031_safety_debt.sql').existsSync(), isTrue);
    expect(sqlOf0031().length, greaterThan(400));
  });

  test('is_parent() is defined, security definer, and reads students', () {
    final String sql = sqlOf0031();
    expect(sql, contains('create or replace function public.is_parent() returns boolean'));
    expect(sql, contains('security definer'));
    expect(sql, contains('from public.students where guardian_id = auth.uid()'));
    expect(sql, contains('grant execute on function public.is_parent() to authenticated'));
  });

  test('the user_role enum is untouched', () {
    final String sql = sqlOf0031();
    expect(sql, isNot(contains('alter type user_role')));
    expect(sql, isNot(contains("add value 'parent'")));
  });

  test('requests carries the PIN attempt columns', () {
    final String sql = sqlOf0031();
    expect(sql, contains('add column if not exists ride_pin_attempts int not null default 0'));
    expect(sql, contains('add column if not exists ride_pin_locked_until timestamptz'));
    expect(sql, contains('check (ride_pin_attempts between 0 and 10)'));
  });

  test('the rides alter is guarded on the table existing', () {
    expect(sqlOf0031(), contains("to_regclass('public.rides')"));
  });

  test('service_types gets the nullable bridge to services', () {
    final String sql = sqlOf0031();
    expect(
      sql,
      contains('add column if not exists service_id uuid references public.services (id) on delete set null'),
    );
    expect(sql, contains('create index if not exists service_types_service_idx'));
    expect(sql, contains('update public.service_types st set service_id = s.id'));
  });

  test('the safety panel flag defaults to false and is idempotent', () {
    expect(
      sqlOf0031(),
      contains("insert into public.app_settings (key, value) values ('safety_panel_enabled', 'false'::jsonb) on conflict (key) do nothing"),
    );
  });

  test('nothing destructive', () {
    final String sql = sqlOf0031();
    for (final String forbidden in <String>[
      'drop table',
      'drop column',
      'rename to',
      'truncate',
    ]) {
      expect(sql, isNot(contains(forbidden)), reason: forbidden);
    }
  });
}
