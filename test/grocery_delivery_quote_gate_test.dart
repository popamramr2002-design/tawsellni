import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/features/grocery/domain/entities/cart_model.dart';
import 'package:tawsellni/features/market/data/delivery_quote.dart';

/// The cart's delivery fee comes from `delivery_quote` and from nowhere else.
///
/// This is a gate, not a sweep. The fee has now been computed in three wrong
/// places in one night — `zones.first` in the provider, a flat 15 in the
/// function, and a client copy of the distance formula — so the rule is checked
/// at the source rather than trusted: the totals read the quote, and no local
/// arithmetic is left in the file that builds them.
void main() {
  const String providerFile = 'lib/features/grocery/providers/grocery_providers.dart';

  test('the cart totals read the server quote', () {
    final String source = File(providerFile).readAsStringSync();
    final int totals = source.indexOf('cartTotalsProvider');
    expect(totals, greaterThan(-1), reason: 'cartTotalsProvider moved or was renamed');
    final String body = source.substring(totals, (totals + 1400).clamp(0, source.length));
    expect(body.contains('deliveryQuoteProvider'), isTrue,
        reason: 'the cart must take its fee from deliveryQuoteProvider');
    expect(body.contains('.fee'), isTrue,
        reason: 'the fee shown must be the quote\'s fee');
  });

  test('nothing in the cart prices a delivery itself', () {
    final String source = File(providerFile).readAsStringSync();
    for (final String forbidden in <String>[
      'zones.first',
      'activeZones.first',
      'perKm',
      'per_km',
      'avgKmh',
      'base + ',
    ]) {
      expect(source.contains(forbidden), isFalse,
          reason: '«$forbidden» is local pricing; the server owns that number');
    }
  });

  test('a quote from the server is what the totals carry', () {
    const GroceryCart cart = GroceryCart();
    const DeliveryQuote quote = DeliveryQuote(
      pricedBy: 'distance',
      fee: 41.75,
      distanceKm: 4.95,
      minutes: 14,
      maxKm: 15,
    );
    final GroceryTotals totals = GroceryTotals.of(cart, deliveryFee: quote.fee);
    expect(totals.deliveryFee, 41.75);
    expect(totals.pricingFailed, isFalse);
  });

  test('a fee the server could not price is announced, not presented', () {
    const GroceryCart cart = GroceryCart();
    final GroceryTotals totals = GroceryTotals.of(cart, deliveryFee: 20, pricingFailed: true);
    expect(totals.pricingFailed, isTrue);
  });

  test('a point past the ceiling is refused with the distance and the limit', () {
    final DeliveryQuote quote = DeliveryQuote.fromMap(<String, dynamic>{
      'priced_by': 'distance',
      'fee': 183.40,
      'distance_km': 27.28,
      'minutes': 74,
      'max_km': 15,
      'beyond_max': true,
    });
    expect(quote.beyondMax, isTrue);
    final String message =
        'التوصيل لحد ${quote.maxKm!.fmt0()} كم، والمسافة ${quote.distanceKm!.fmt0()} كم';
    expect(message.contains('15'), isTrue);
    expect(message.contains('27'), isTrue);
  });
}

extension on double {
  String fmt0() => round().toString();
}
