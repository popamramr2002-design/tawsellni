import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// A kitchen order paid from the wallet must actually take the money.
///
/// Today it does not: `place_kitchen_order` validates `payment_method`, stores
/// it, and never touches `wallets`, so «من المحفظة» is a label on a free meal.
/// The fix is a branch in that function; this file is the contract it has to
/// meet, written before the fix so it cannot be argued with afterwards.
///
/// The debit is the deposit, because a partial payment landed in `20270216`:
/// `v_paid := kitchen_deposit_for(v_total)`, and the rest is collected at the
/// door. The assertion is that the amount comes from the server, not that any
/// particular variable is named — pinning `v_total` is what made this file wrong
/// the first time, and it will be wrong again in six months if it is put back.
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

  /// The definition in force: the **last** `create or replace` in migration
  /// order, because every later replacement wins in the database too. Reading the
  /// first one — as this test first did — asserts against a function that is no
  /// longer running.
  ///
  /// Bodies are delimited either the hand-written way (`end $$;`) or the
  /// pg_dump way (`AS $function$ … $function$;`), and a file may define the
  /// function once; the reader accepts both and never matches a `revoke … on
  /// function` line.
  String latestPlaceOrder() {
    String? body;
    final RegExp definition = RegExp(
      r'create\s+or\s+replace\s+function\s+public\.place_kitchen_order\s*\(',
      caseSensitive: false,
    );
    for (final File file in files) {
      final String source = file.readAsStringSync();
      for (final RegExpMatch match in definition.allMatches(source)) {
        final int start = match.start;
        final List<int> ends = <int>[
          source.indexOf(r'$function$;', start),
          source.indexOf(r'end $$;', start),
        ].where((int index) => index > start).toList(growable: false);
        final int end = ends.isEmpty
            ? source.length
            : ends.reduce((int a, int b) => a < b ? a : b);
        body = source.substring(start, end);
      }
    }
    expect(body, isNotNull,
        reason: 'place_kitchen_order is not defined anywhere');
    return body!;
  }

  group('a wallet order moves money', () {
    test('the wallet is debited, not just labelled', () {
      final String body = latestPlaceOrder();
      expect(body, contains('update public.wallets'));
      // The debit subtracts an amount the database computed, never one the app
      // sent. Since the deposit feature (20270230) that amount is `v_paid` —
      // `kitchen_deposit_for(v_total)` — and the rest is collected at the door,
      // so this reads the debit itself and then proves where its number came
      // from. Asserting `- v_total` was this test's first form and it went stale
      // the day a deposit existed; it said "no debit" about a correct one.
      expect(
        RegExp(r'balance\s*=\s*balance\s*-\s*v_(paid|total)').hasMatch(body),
        isTrue,
      );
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
      // What leaves the wallet is `v_paid`, and `v_paid` is derived inside the
      // function from `v_total`, which is derived from `kitchen_dishes`. At a
      // deposit of 100% the two are equal; at any other percent the difference
      // is money the captain collects, not a debt. Either way the number is the
      // server's.
      expect(
        RegExp(r'balance\s*=\s*balance\s*-\s*v_(paid|total)').hasMatch(body),
        isTrue,
      );
      expect(
          RegExp(r'v_paid\s*:=\s*public\.kitchen_deposit_for\s*\(\s*v_total\s*\)')
              .hasMatch(body),
          isTrue);
      // The client's own arithmetic must never be what leaves the wallet, and no
      // parameter of this function carries a total for it to trust.
      expect(RegExp(r'p_total').hasMatch(body), isFalse);
    });

    test('the debit is written to the ledger, with the order as its reference',
        () {
      final String body = latestPlaceOrder();
      expect(body, contains('insert into public.transactions'));
      expect(body, contains("'adjustment'"));
      // The reference may be built as `'kitchen_order:' || v_order_id` or stored
      // as the id alone. What matters is that the ledger line can be traced back
      // to this order.
      expect(RegExp(r"kitchen_order|ref\s*:?=\s*v_order_id").hasMatch(body),
          isTrue);
    });

    test('cash orders are untouched', () {
      final String body = latestPlaceOrder();
      // The branch is guarded by the method, so a cash order never reaches it.
      // Quoting style is not the contract; the guard is.
      expect(RegExp(r"if\s+p_payment_method\s*=\s*'wallet'").hasMatch(body),
          isTrue);
    });

    test('the balance is locked before the order row exists', () {
      final String body = latestPlaceOrder();
      // The guarantee is "a refused order leaves nothing behind", and it holds
      // only while the check sits above the insert. The refusal code appearing
      // earlier is not enough: someone tidying up could move the whole wallet
      // block down beside the debit and every other assertion here would still
      // pass. This one would not.
      final int lock = body.indexOf('for update');
      final int insert = body.indexOf('insert into public.kitchen_orders');
      expect(lock, greaterThan(0));
      expect(insert, greaterThan(lock));
    });

    test('the idempotency lookup runs before the balance is even read', () {
      final String body = latestPlaceOrder();
      // Order matters between these two: the lookup first means a double tap is
      // free, not merely harmless. The other way round, the second tap locks the
      // wallet and checks a balance that the first tap has already spent.
      final int lookup = body.indexOf('select response into v_existing');
      final int lock = body.indexOf('for update');
      expect(lookup, greaterThan(0));
      expect(lock, greaterThan(lookup));
    });

    test('a retry with the same idempotency key does not debit twice', () {
      final String body = latestPlaceOrder();
      expect(body, contains('p_idempotency_key'));
      expect(body, contains('v_existing'));
      final int guard = body.indexOf('v_existing');
      final int debit = body.indexOf('update public.wallets');
      expect(guard, lessThan(debit),
          reason: 'the idempotent path must return before the debit');
    });
  });
}
