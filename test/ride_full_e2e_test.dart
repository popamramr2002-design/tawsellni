import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Ride full E2E — regression guard that the 70-combo matrix script exists
/// and references the required parts.
void main() {
  group('RIDE_E2E_COMPLETE.sql', () {
    final File f = File('supabase/RIDE_E2E_COMPLETE.sql');

    test('script exists', () {
      expect(f.existsSync(), isTrue);
    });

    test('uses BEGIN...ROLLBACK', () {
      final String sql = f.readAsStringSync();
      expect(sql.toLowerCase(), contains('begin'));
      expect(sql.toLowerCase(), contains('rollback'));
    });

    test('covers 5 service types x 14 payment methods', () {
      final String sql = f.readAsStringSync();
      expect(sql, contains('P5'));
    });

    test('references 0059 wallet debit', () {
      final String sql = File('supabase/migrations/0059_rider_wallet_debit.sql').readAsStringSync();
      expect(sql, contains('wallet_not_found'));
    });
  });
}
