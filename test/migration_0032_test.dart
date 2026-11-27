import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Phase A — Step 5: the female-driver migration and the constraints it closes.
String sqlOf(String file) => File('supabase/migrations/$file')
    .readAsStringSync()
    .split('\n')
    .where((String line) => !line.trimLeft().startsWith('--'))
    .join('\n')
    .replaceAll(RegExp(r'\s+'), ' ')
    .toLowerCase();

void main() {
  final String sql = sqlOf('0032_tier_and_female_driver.sql');

  test('the file exists and follows 0031', () {
    expect(File('supabase/migrations/0032_tier_and_female_driver.sql').existsSync(), isTrue);
    expect(sql.length, greaterThan(800));
  });

  test('users.gender is added with a guarded check', () {
    expect(sql, contains('alter table public.users add column if not exists gender text'));
    expect(sql, contains("check (gender is null or gender in ('male', 'female'))"));
  });

  test('the rider preference is a boolean defaulting to false', () {
    expect(
      sql,
      contains('alter table public.user_safety_settings add column if not exists female_driver_only boolean not null default false'),
    );
  });

  test('the captain side stores the verification flag and its document', () {
    expect(
      sql,
      contains('add column if not exists is_female_verified boolean not null default false'),
    );
    expect(sql, contains('add column if not exists female_verification_doc_url text'));
    expect(sql, contains('captain_profiles_female_idx'));
  });

  test('eligible_captains_for_ride filters on verification when the preference is on', () {
    expect(
      sql,
      contains('create or replace function public.eligible_captains_for_ride( p_rider_id uuid, p_ride_id uuid ) returns table (captain_id uuid)'),
    );
    expect(sql, contains('security definer'));
    expect(sql, contains('select female_driver_only into v_female_only'));
    expect(sql, contains('where cp.is_female_verified = true and cp.docs_verified = true'));
    expect(sql, contains('where cp.docs_verified = true'));
    expect(sql, contains('grant execute on function public.eligible_captains_for_ride(uuid, uuid) to authenticated'));
  });

  test('the RPC is idempotent (create or replace) and never drops the enum', () {
    expect(sql, isNot(contains('drop function')));
    expect(sql, isNot(contains('alter type user_role')));
  });

  test('the service_types bridge becomes NOT NULL only when fully backfilled', () {
    expect(sql, contains('if not exists (select 1 from public.service_types where service_id is null) then'));
    expect(sql, contains('alter table public.service_types alter column service_id set not null'));
  });

  test('the missing constraints are added with duplicate guards', () {
    for (final String constraint in <String>[
      'user_safety_settings_contacts_check',
      'requests_ride_pin_format_check',
      'requests_shared_with_limit_check',
      'services_code_format_check',
      'payment_methods_code_format_check',
      'school_invoices_discount_check',
      'school_invoices_total_check',
    ]) {
      expect(sql, contains(constraint), reason: constraint);
    }
    expect(sql, contains(r"check (ride_pin is null or ride_pin ~ '^[0-9]{4}$')"));
    expect(sql, contains("check (jsonb_typeof(emergency_contacts) = 'array'"));
  });

  test('everything is guarded with IF NOT EXISTS / duplicate guards', () {
    expect(RegExp(r'add column (?!if not exists)').hasMatch(sql), isFalse);
    expect(RegExp(r'create index (?!if not exists)').hasMatch(sql), isFalse);
    expect(RegExp(r'create table (?!if not exists)').hasMatch(sql), isFalse);
  });

  test('nothing destructive', () {
    for (final String forbidden in <String>[
      'drop table',
      'drop column',
      'rename to',
      'truncate',
    ]) {
      expect(sql, isNot(contains(forbidden)), reason: forbidden);
    }
  });

  test('the verification script and guide exist', () {
    expect(File('supabase/verify_migrations.sql').existsSync(), isTrue);
    expect(File('supabase/TESTING_GUIDE.md').existsSync(), isTrue);

    final String verify = File('supabase/verify_migrations.sql').readAsStringSync();
    expect(verify, contains("'user_safety_settings.female_driver_only'"));
    expect(verify, contains("'users.gender'"));
    expect(verify, contains("'eligible_captains_for_ride(uuid,uuid)'"));
    expect(verify, contains("'captain_profiles.is_female_verified'"));
  });
}
