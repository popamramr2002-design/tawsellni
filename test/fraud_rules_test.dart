import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/features/fraud/fraud_rules.dart';

/// F13 — thresholds are product decisions; the test pins them so a later change
/// is deliberate.
void main() {
  group('FraudRules', () {
    test('ride velocity fires above ten rides an hour', () {
      expect(FraudRules.evaluateRideVelocity(10), isEmpty);
      expect(FraudRules.evaluateRideVelocity(11).single.rule, 'ride_velocity');
      expect(FraudRules.evaluateRideVelocity(null), isEmpty);
    });

    test('shared IP and cancellation rate use their limits', () {
      expect(FraudRules.evaluateSharedIp(4), isEmpty);
      expect(FraudRules.evaluateSharedIp(5).single.severity, FraudSeverity.critical);
      expect(FraudRules.evaluateCancellationRate(cancelled: 3, total: 10), isEmpty);
      expect(
        FraudRules.evaluateCancellationRate(cancelled: 4, total: 10).single.rule,
        'captain_cancel_rate',
      );
      expect(FraudRules.evaluateCancellationRate(cancelled: 2, total: 2), isEmpty,
          reason: 'too few trips to judge');
    });

    test('low rating needs ten trips, failed payments need more than three', () {
      expect(FraudRules.evaluateRating(rating: 3.0, ratedTrips: 9), isEmpty);
      expect(FraudRules.evaluateRating(rating: 3.0, ratedTrips: 10).single.rule, 'low_rating');
      expect(FraudRules.evaluateRating(rating: 4.5, ratedTrips: 50), isEmpty);
      expect(FraudRules.evaluateFailedPayments(3), isEmpty);
      expect(
        FraudRules.evaluateFailedPayments(4).single.details['action'],
        'block_payments_5m',
      );
      final List<FraudSignal> all = FraudRules.evaluateAll(const FraudSnapshot(
        ridesLastHour: 20,
        accountsOnSameIp: 6,
        cancelledTrips: 5,
        totalTrips: 10,
        rating: 2,
        ratedTrips: 20,
        failedPaymentsLastHour: 4,
      ));
      expect(all.map((FraudSignal s) => s.rule).toSet(), <String>{
        'ride_velocity',
        'shared_ip',
        'captain_cancel_rate',
        'low_rating',
        'failed_payments',
      });
    });
  });
}
