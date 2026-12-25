import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/features/market/data/delivery_pricing.dart';

/// The server's rule, written out a second time and independently of the app:
///
///   km      := round(straight_line_km, 2)
///   minutes := round(km / avg_kmh * 60, 2)
///   fee     := round(base + per_km * km + per_minute * minutes, 2)
///
/// The cart has to land on this number, not near it. The day the two drift
/// apart, this test fails rather than a customer's receipt.
double serverFee(double km, {double base = 10, double perKm = 5, double perMinute = 0.5, double avgKmh = 22}) {
  final double d = (km * 100).roundToDouble() / 100;
  final double minutes = ((d / avgKmh * 60) * 100).roundToDouble() / 100;
  return ((base + perKm * d + perMinute * minutes) * 100).roundToDouble() / 100;
}

void main() {
  setUp(DeliveryPricing.debugReset);
  tearDown(DeliveryPricing.debugReset);

  test('the cart prices a distance the way the server does', () {
    const DeliveryPricing pricing = DeliveryPricing.fallback;
    for (final double km in <double>[0.4, 1, 3.3333, 4.6666, 7.05, 12.999, 15]) {
      expect(pricing.quote(km).fee, serverFee(km), reason: '$km km');
    }
  });

  test('kilometres are rounded before they are priced', () {
    const DeliveryPricing pricing = DeliveryPricing.fallback;
    // Two points a metre apart must not produce two different fees.
    expect(pricing.quote(4.66661).fee, pricing.quote(4.67).fee);
    expect(pricing.quote(4.66661).km, 4.67);
  });

  test('minutes come from the panel speed and are rounded the same way', () {
    const DeliveryPricing pricing = DeliveryPricing.fallback;
    final DeliveryQuote quote = pricing.quote(4.6666);
    expect(quote.minutes, 12.74); // 4.67 / 22 * 60 = 12.7363…
    expect(quote.fee, 39.72); // 10 + 23.35 + 6.37
  });

  test('the three lines the cart shows add up to the fee', () {
    const DeliveryPricing pricing = DeliveryPricing.fallback;
    for (final double km in <double>[0, 0.5, 2.22, 4.6666, 9.87, 15]) {
      final DeliveryQuote quote = pricing.quote(km);
      expect(
        (quote.base + quote.distanceCharge + quote.timeCharge) * 100 ~/ 1,
        quote.fee * 100 ~/ 1,
        reason: '$km km',
      );
    }
  });

  test('no distance is charged as the base alone', () {
    const DeliveryPricing pricing = DeliveryPricing.fallback;
    expect(pricing.quote(0).fee, pricing.base);
    expect(pricing.quote(-3).fee, pricing.base);
  });

  test('the maximum distance is a boundary, not a suggestion', () {
    const DeliveryPricing pricing = DeliveryPricing.fallback;
    expect(pricing.maxDistanceKm, 15);
    expect(pricing.withinLimit(15), isTrue);
    expect(pricing.withinLimit(15.004), isTrue); // rounds to 15.00
    expect(pricing.withinLimit(15.01), isFalse);
  });

  test('a panel row that changes the rule changes the quote', () {
    DeliveryPricing.debugOverride(
      const DeliveryPricing(base: 12, perKm: 6, perMinute: 1, avgKmh: 20, maxDistanceKm: 25),
    );
    final DeliveryQuote quote = DeliveryPricing.current.quote(5);
    expect(quote.minutes, 15);
    expect(quote.fee, serverFee(5, base: 12, perKm: 6, perMinute: 1, avgKmh: 20));
    expect(DeliveryPricing.current.withinLimit(24), isTrue);
  });
}
