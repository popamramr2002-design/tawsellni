import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Structural checks for `0037_captain_screens.sql`. They assert the text the
/// migration must keep — the applied database is verified separately by
/// `supabase/verify_0037.sql` and by the queries in the migration footer.
void main() {
  final String sql = File('supabase/migrations/0037_captain_screens.sql').readAsStringSync();

  group('vehicle photos', () {
    test('adds the three photo columns idempotently', () {
      for (final String column in <String>['photo_front_url', 'photo_back_url', 'photo_plate_url']) {
        expect(
          sql.contains('alter table public.vehicles add column if not exists $column text;'),
          isTrue,
          reason: 'missing $column',
        );
      }
    });

    test('documents that the paths live in the private bucket', () {
      expect(sql.toLowerCase(), contains('documents'));
      expect(sql, contains('createSignedUrl'));
    });
  });

  group('verify_ride_pin', () {
    test('is created with create or replace (re-runnable)', () {
      expect(
        sql.contains('create or replace function public.verify_ride_pin(p_trip_id uuid, p_pin text)'),
        isTrue,
      );
    });

    test('is security definer with a pinned search_path', () {
      expect(sql, contains('security definer'));
      expect(sql, contains('set search_path = public'));
    });

    test('returns jsonb so a wrong PIN is a value, not an exception', () {
      expect(sql, contains('returns jsonb'));
      expect(sql, isNot(contains('raise exception')));
    });

    test('locks after three attempts for sixty seconds', () {
      expect(sql, contains('v_attempts >= 3'));
      expect(sql, contains("interval '60 seconds'"));
    });

    test('clears the counters on a correct PIN', () {
      expect(sql, contains('set ride_pin_attempts = 0, ride_pin_locked_until = null'));
    });

    test('only the trip captain or an admin may call it', () {
      expect(sql, contains('t.captain_id = v_uid or public.is_admin()'));
      expect(sql, contains("'forbidden'"));
    });

    test('distinguishes every answer the screen renders', () {
      for (final String code in <String>[
        'ok',
        'wrong',
        'locked',
        'no_pin',
        'forbidden',
        'trip_not_found',
        'unauthorized',
      ]) {
        expect(sql.contains("'code', '$code'"), isTrue, reason: 'missing code $code');
      }
    });

    test('is granted to authenticated and revoked from public', () {
      expect(
        sql.contains('revoke all on function public.verify_ride_pin(uuid, text) from public;'),
        isTrue,
      );
      expect(
        sql.contains('grant execute on function public.verify_ride_pin(uuid, text) to authenticated;'),
        isTrue,
      );
    });

    test('never writes the PIN back to the client', () {
      expect(sql, isNot(contains("'pin', v_pin")));
      expect(sql, isNot(contains('select v_pin')));
    });
  });
}
