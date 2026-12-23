import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// A kitchen order paid from the wallet must actually take the money.
///
/// Today it does not: `place_kitchen_order` validates `payment_method`, stores
/// it, and never touches `wallets`, so «من المحفظة» is a label on a free meal.
/// The fix is a branch in that function; this file is the contract it has to
/// meet, written before the fix so it cannot be argued with afterwards.
///
/// There is no Postgres in this test environment, so the assertions are on the
/// function's text — the same way `kitchen_rls_test.dart` states the scoping.
/// Each one is a behaviour that would otherwise fail silently in her hands.
void main() {
  final Directory migrations = Directory('supabase/migrations');
  final List<File> files = migrations
      .listSync()
      .whereType<File>()
      .where((File file) => file.path.endsWith('.sql'))
      .toList(growable: false)
    ..sort((File a, File b) => a.path.compareTo(b.path));

  /// The newest definition of `place_kitchen_order` in the migration set: a
  /// later file replaces an earlier one, exactly as the database would.
  String latestPlaceOrder() {
    String? body;
    for (final File file in files) {
      final String source = file.readAsStringSync();
      final int start = source.lastIndexOf('function public.place_kitchen_order(');
      if (start < 0) continue;
      final int end = source.indexOf(r'end $$;', start);
      if (end < 0) continue;
      body = source.substring(start, end);
    }
    expect(body, isNotNull, reason: 'place_kitchen_order is not defined anywhere');
    return body!;
  }

  group('a wallet order moves money', () {
    test('the wallet is debited, not just labelled', () {
      final String body = latestPlaceOrder();
      expect(body, contains('update public.wallets'));
      expect(body, contains('balance - v_total'));
    });

    test('a missing wallet is refused, not created silently', () {
      final String body = latestPlaceOrder();
      expect(body, contains("'wallet_not_found'"));
    });

    test('a short balance is refused with a code the screen can read', () {
      final String body = latestPlaceOrder();
      expect(body, contains("'insufficient_balance'"));
      // The refusal must happen before the order row exists, so a refused order
      // does not leave a pending kitchen order with no payment behind it.
      final int refusal = body.indexOf("'insufficient_balance'");
      final int insert = body.indexOf('insert into public.kitchen_orders');
      expect(refusal, greaterThan(0));
      expect(insert, greaterThan(refusal));
    });

    test('the exact amount is debited, and it is the server total', () {
      final String body = latestPlaceOrder();
      expect(body, contains('balance - v_total'));
      // `v_total` is computed from kitchen_dishes inside the function; the
      // client's own arithmetic must never be what leaves the wallet.
      expect(body, isNot(contains('p_total')));
    });

    test('the debit is written to the ledger, with the order as its reference', () {
      final String body = latestPlaceOrder();
      expect(body, contains('insert into public.transactions'));
      expect(body, contains("'adjustment'"));
      expect(body, contains("'kitchen_order:'"));
    });

    test('cash orders are untouched', () {
      final String body = latestPlaceOrder();
      // The branch is guarded by the method, so a cash order never reaches it.
      expect(body, contains("if p_payment_method = 'wallet' then"));
    });

    test('a retry with the same idempotency key does not debit twice', () {
      final String body = latestPlaceOrder();
      expect(body, contains('p_idempotency_key'));
      expect(body, contains('v_existing'));
      final int guard = body.indexOf('v_existing');
      final int debit = body.indexOf('update public.wallets');
      expect(guard, lessThan(debit), reason: 'the idempotent path must return before the debit');
    });
  });
}
