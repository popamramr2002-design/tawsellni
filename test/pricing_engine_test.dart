import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/features/rider_orders/domain/entities/service_type.dart';
import 'package:tawsellni/features/rider_orders/domain/pricing_engine.dart';

void main() {
  const PricingEngine engine = PricingEngine();
  const ServiceType sedan = ServiceType(
    id: 's1',
    code: 'sedan',
    name: 'ملاكي',
    icon: 'directions_car',
    baseFare: 15,
    perKm: 7,
    perMin: 1,
    minFare: 30,
  );
  const ServiceType freight = ServiceType(
    id: 's2',
    code: 'freight',
    name: 'شحن ونقل',
    icon: 'local_shipping',
    baseFare: 40,
    perKm: 11,
    perMin: 1.2,
    minFare: 150,
  );

  group('PricingEngine multi-destination (hourly)', () {
    test('charges every started hour at the admin rate', () {
      final FareEstimate estimate = engine.estimate(
        service: sedan,
        distanceKm: 18,
        durationMin: 95,
        multiDestination: true,
        hourlyRate: 100,
      );
      // 95 minutes → two started hours × 100.
      expect(estimate.isHourly, isTrue);
      expect(estimate.billableHours, 2);
      expect(estimate.suggested, 200);
      expect(estimate.distanceKm, 18);
    });

    test('rounds a short trip up to one whole hour and respects the minimum', () {
      final FareEstimate estimate = engine.estimate(
        service: sedan,
        distanceKm: 2,
        durationMin: 12,
        multiDestination: true,
        hourlyRate: 25,
      );
      expect(estimate.billableHours, 1);
      expect(estimate.raw, 25);
      expect(estimate.suggested, sedan.minFare);
    });

    test('falls back to the distance fare when no hourly rate is set', () {
      final FareEstimate estimate = engine.estimate(
        service: sedan,
        distanceKm: 10,
        durationMin: 20,
        multiDestination: true,
      );
      expect(estimate.isHourly, isFalse);
      expect(estimate.suggested, 105);
    });

    test('per-vehicle hourly rate wins over the catalogue default', () {
      final FareEstimate estimate = engine.estimate(
        service: sedan,
        distanceKm: 10,
        durationMin: 60,
        multiDestination: true,
        hourlyRate: 250,
      );
      expect(estimate.hourlyRate, 250);
      expect(estimate.suggested, 250);
    });
  });

  group('PricingEngine.estimate', () {
    test('applies base fare + per km + per minute', () {
      final FareEstimate estimate = engine.estimate(
        service: sedan,
        distanceKm: 10,
        durationMin: 20,
      );
      // 15 + (7 * 10) + (1 * 20)
      expect(estimate.raw, 105);
      expect(estimate.suggested, 105);
      expect(estimate.wasClampedToMinimum, isFalse);
    });

    test('never goes below the service minimum fare', () {
      final FareEstimate estimate = engine.estimate(
        service: sedan,
        distanceKm: 0.5,
        durationMin: 2,
      );
      expect(estimate.raw, lessThan(sedan.minFare));
      expect(estimate.suggested, sedan.minFare);
      expect(estimate.wasClampedToMinimum, isTrue);
    });

    test('freight minimum fare is respected', () {
      final FareEstimate estimate = engine.estimate(
        service: freight,
        distanceKm: 2,
        durationMin: 10,
      );
      expect(estimate.suggested, 150);
    });

    test('round trips apply the 1.85 multiplier', () {
      final FareEstimate oneWay =
          engine.estimate(service: sedan, distanceKm: 10, durationMin: 20);
      final FareEstimate round =
          engine.estimate(service: sedan, distanceKm: 10, durationMin: 20, roundTrip: true);
      expect(round.suggested, closeTo(oneWay.raw * 1.85, 0.01));
    });

    test('extra stops add a base-fare fraction per stop', () {
      final FareEstimate withStops = engine.estimate(
        service: sedan,
        distanceKm: 10,
        durationMin: 20,
        extraStops: 2,
      );
      expect(withStops.suggested, closeTo(105 + (15 * 0.35 * 2), 0.01));
    });

    test('negative distance and duration are treated as zero', () {
      final FareEstimate estimate = engine.estimate(
        service: sedan,
        distanceKm: -4,
        durationMin: -10,
      );
      expect(estimate.distanceKm, 0);
      expect(estimate.durationMin, 0);
      expect(estimate.suggested, sedan.minFare);
    });

    test('surge multiplies the fare and cannot go negative', () {
      final FareEstimate surged = engine.estimate(
        service: sedan,
        distanceKm: 10,
        durationMin: 20,
        surge: 0.2,
      );
      expect(surged.suggested, closeTo(126, 0.01));
      final FareEstimate negativeSurge = engine.estimate(
        service: sedan,
        distanceKm: 10,
        durationMin: 20,
        surge: -0.5,
      );
      expect(negativeSurge.suggested, 105);
    });
  });

  group('PricingEngine.quickPicks', () {
    test('returns ascending prices rounded to the nearest five', () {
      final List<double> picks = engine.quickPicks(87.3);
      expect(picks, isNotEmpty);
      for (final double price in picks) {
        expect(price % 5, 0);
      }
      final List<double> sorted = List<double>.of(picks)..sort();
      expect(picks, sorted);
      expect(picks.contains(85) || picks.contains(90), isTrue);
    });

    test('deduplicates identical chips for very small fares', () {
      final List<double> picks = engine.quickPicks(1);
      expect(picks.toSet().length, picks.length);
    });
  });
}
