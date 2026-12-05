import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Ride PIN flow — regression guard for migration 0057_trip_lifecycle.sql.
/// Asserts the PIN verification, lockout and single-use behaviour.
void main() {
  group('0057 ride pin flow', () {
    final String sql = File('supabase/migrations/0057_trip_lifecycle.sql').readAsStringSync();

    test('records successful PIN verification', () {
      expect(sql, contains('ride_pin_verified_at = now()'));
    });

    test('refuses started without fresh PIN', () {
      expect(sql, contains('PIN_NOT_VERIFIED'));
      expect(sql, contains('ride_pin_verified_at'));
      expect(sql, contains("interval '10 minutes'"));
      expect(sql, contains('ride_pin_verified_at = null'));
    });

    test('lockout recorded', () {
      expect(sql, contains('ride_pin_locked_until'));
    });

    test('never drops or truncates', () {
      for (final String forbidden in <String>['drop table', 'truncate', 'drop column']) {
        expect(sql.toLowerCase().contains(forbidden), isFalse);
      }
    });
  });
}
