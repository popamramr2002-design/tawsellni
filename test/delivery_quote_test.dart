import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/features/market/data/delivery_quote.dart';

void main() {
  test('inside a region the quote is that region and its fixed fee', () {
    final DeliveryQuote quote = DeliveryQuote.fromMap(<String, dynamic>{
      'priced_by': 'zone',
      'zone': 'المعادي',
      'fee': 20,
      'max_km': null,
      'beyond_max': false,
    });
    expect(quote.byZone, isTrue);
    expect(quote.zoneName, 'المعادي');
    expect(quote.fee, 20);
    expect(quote.beyondMax, isFalse);
    expect(quote.distanceKm, isNull);
  });

  test('outside every region the quote is distance and time', () {
    final DeliveryQuote quote = DeliveryQuote.fromMap(<String, dynamic>{
      'priced_by': 'distance',
      'fee': 41.75,
      'distance_km': 4.95,
      'minutes': 14,
      'max_km': 15,
      'beyond_max': false,
    });
    expect(quote.byDistance, isTrue);
    expect(quote.fee, 41.75);
    expect(quote.distanceKm, 4.95);
    expect(quote.minutes, 14);
    expect(quote.maxKm, 15);
    expect(quote.beyondMax, isFalse);
  });

  test('a point past the ceiling is priced and flagged, not hidden', () {
    final DeliveryQuote quote = DeliveryQuote.fromMap(<String, dynamic>{
      'priced_by': 'distance',
      'fee': 183.40,
      'distance_km': 27.28,
      'minutes': 74,
      'max_km': 15,
      'beyond_max': true,
    });
    expect(quote.beyondMax, isTrue);
    expect(quote.distanceKm, 27.28);
    expect(quote.maxKm, 15);
    // The refusal the customer reads is built from these two numbers.
    expect(quote.distanceKm!.round(), 27);
    expect(quote.maxKm, 15);
  });

  test('numbers arriving as strings are still numbers', () {
    final DeliveryQuote quote = DeliveryQuote.fromMap(<String, dynamic>{
      'priced_by': 'distance',
      'fee': '41.75',
      'distance_km': '4.95',
      'minutes': '14.0',
      'max_km': '15',
      'beyond_max': false,
    });
    expect(quote.fee, 41.75);
    expect(quote.distanceKm, 4.95);
    expect(quote.minutes, 14);
  });
}
