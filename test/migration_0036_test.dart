import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String read(String path) => File(path).readAsStringSync();

void main() {
  final String sql = read('supabase/migrations/0036_school_parent_tables.sql');
  final String lower = sql.toLowerCase();

  test('creates the three Step 9 tables idempotently', () {
    expect(lower, contains('create table if not exists public.absence_reports'));
    expect(lower, contains('create table if not exists public.school_attendance'));
    expect(lower, contains('create table if not exists public.parent_messages'));
  });

  test('adds the student columns the registration screen writes', () {
    for (final String column in <String>[
      'blood_type',
      'medical_notes',
      'pickup_address',
      'pickup_lat',
      'pickup_lng',
      'emergency_contacts',
      'line_id',
    ]) {
      expect(
        lower,
        contains('add column if not exists $column'),
        reason: 'students.$column',
      );
    }
  });

  test('line_id points at the subscribed seat, not at school_routes', () {
    expect(
      lower,
      contains('line_id uuid references public.school_subscriptions (id)'),
    );
    expect(lower, contains('on delete set null'));
  });

  test('one absence notice and one mark per child per day', () {
    expect('unique (student_id, date)'.allMatches(lower).length, 2);
  });

  test('the captain\'s matron contact is stored on the subscription', () {
    expect(lower, contains('add column if not exists matron_name'));
    expect(lower, contains('add column if not exists matron_phone'));
  });

  test('RLS is on and every new table has a policy', () {
    expect('enable row level security'.allMatches(lower).length, 3);
    expect(lower, contains('create policy absence_reports_guardian'));
    expect(lower, contains('create policy school_attendance_read'));
    expect(lower, contains('create policy school_attendance_write'));
    expect(lower, contains('create policy parent_messages_parties'));
    expect(lower, contains('create policy parent_messages_insert'));
    expect(lower, contains('guardian_id = auth.uid()'));
    expect(lower, contains('sender_id = auth.uid()'));
  });

  test('the four indexes exist and are justified', () {
    for (final String index in <String>[
      'idx_absence_reports_student_date',
      'idx_school_attendance_line_date',
      'idx_parent_messages_line_created',
      'idx_students_line_active',
    ]) {
      expect(lower, contains('create index if not exists $index'));
    }
    expect('-- reason:'.allMatches(lower).length, greaterThanOrEqualTo(4));
    expect('-- source:'.allMatches(lower).length, greaterThanOrEqualTo(4));
    expect('-- priority:'.allMatches(lower).length, greaterThanOrEqualTo(4));
  });

  test('paying an invoice is stamped server-side for the owner only', () {
    expect(lower, contains('function public.pay_school_invoice'));
    expect(lower, contains('guardian_id = auth.uid()'));
    expect(lower, contains('grant execute on function public.pay_school_invoice'));
    expect(lower, contains('grant execute on function public.pay_school_invoice(uuid, text) to authenticated'));
  });

  test('the Android bundle carries the migration exactly once', () {
    final String bundle = read('supabase/APPLY_ALL.sql');
    expect(
      '0036_school_parent_tables.sql'.allMatches(bundle).length,
      1,
    );
    expect(bundle, contains('public.parent_messages'));
    expect(bundle, contains('public.pay_school_invoice'));
  });
}
