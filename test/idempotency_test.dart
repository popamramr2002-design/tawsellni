import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/resilience/idempotency_key.dart';
import 'package:tawsellni/features/rides/data/ride_repository.dart';
import 'package:tawsellni/features/rides/domain/entities/ride_models.dart';
import 'package:tawsellni/features/rides/domain/ride_pricing.dart';

/// F8.1 — the same booking inside the window must produce the same key, so the
/// unique index (0045) turns a double tap into one ride.
RideBookingDraft draft({double total = 100}) => RideBookingDraft(
      from: const RidePlace(label: 'Tahrir', lat: 30.0444, lng: 31.2357),
      to: const RidePlace(label: 'Maadi', lat: 29.9602, lng: 31.2569),
      vehicleKey: 'private',
      vehicleLabel: 'ملاكي',
      paymentMethod: 'cash',
      quote: RideQuote(
        base: total - 5,
        surgeAmount: 0,
        tierMultiplier: 1,
        serviceFee: 5,
        total: total,
        distanceKm: 8,
      ),
    );

void main() {
  group('IdempotencyKey', () {
    final DateTime at = DateTime.utc(2026, 1, 1, 12, 0, 30);

    test('is stable for the same booking inside the two-minute window', () {
      final String first =
          IdempotencyKey.forBooking(draft: draft(), riderId: 'r1', at: at);
      final String second = IdempotencyKey.forBooking(
        draft: draft(),
        riderId: 'r1',
        at: at.add(const Duration(seconds: 60)),
      );
      expect(first, second);
      expect(first, startsWith('ride_'));
      expect(first.length, greaterThan(10));
    });

    test('changes with the window, the price and the rider', () {
      final String base = IdempotencyKey.forBooking(draft: draft(), riderId: 'r1', at: at);
      final String later = IdempotencyKey.forBooking(
        draft: draft(),
        riderId: 'r1',
        at: at.add(const Duration(minutes: 3)),
      );
      final String pricier =
          IdempotencyKey.forBooking(draft: draft(total: 120), riderId: 'r1', at: at);
      final String otherRider =
          IdempotencyKey.forBooking(draft: draft(), riderId: 'r2', at: at);
      expect(<String>{base, later, pricier, otherRider}, hasLength(4));
    });

    test('a shorter window splits the bucket', () {
      final String first = IdempotencyKey.forBooking(
        draft: draft(),
        riderId: 'r1',
        at: at,
        window: const Duration(seconds: 30),
      );
      final String second = IdempotencyKey.forBooking(
        draft: draft(),
        riderId: 'r1',
        at: at.add(const Duration(seconds: 31)),
        window: const Duration(seconds: 30),
      );
      expect(first, isNot(second));
    });
  });
}
