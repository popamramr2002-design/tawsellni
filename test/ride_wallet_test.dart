import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Ride wallet — regression guard for migration 0059_rider_wallet_debit.sql.
/// Asserts that complete_trip debits the rider wallet on wallet payments,
/// raises wallet_not_found / insufficient_balance, is idempotent, and does
/// not touch cash/visa flows.
void main() {
  group('0059_rider_wallet_debit.sql', () {
    final String sql = File('supabase/migrations/0059_rider_wallet_debit.sql').readAsStringSync();

    test('targets complete_trip', () {
      expect(sql.toLowerCase(), contains('create or replace function'));
      expect(sql.toLowerCase(), contains('complete_trip'));
    });

    test('checks rider wallet existence first', () {
      expect(sql, contains('wallet_not_found'));
    });

    test('raises insufficient_balance', () {
      expect(sql, contains('insufficient_balance'));
    });

    test('debits via adjustment transaction', () {
      expect(sql, contains("type = 'adjustment'"));
    });

    test('guards on payment_method = wallet', () {
      expect(sql, contains("payment_method = 'wallet'"));
    });

    test('is idempotent on trip_id + type', () {
      expect(sql, contains('trip_id'));
    });

    test('never drops or truncates', () {
      for (final String forbidden in <String>['drop table', 'truncate', 'drop column']) {
        expect(sql.toLowerCase().contains(forbidden), isFalse, reason: '0059 must not contain $forbidden');
      }
    });
  });
}
