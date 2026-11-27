import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/features/safety/domain/sos_alert_policy.dart';

/// F0.3 / DEBT-031 — one open alert per ride. The policy is what the repository
/// applies after its `status = 'open'` lookup; the live insert stays an E2E step
/// (Part G).
void main() {
  group('SosAlertPolicy', () {
    test('the first SOS plans one alert row', () {
      final SosAlertPolicy policy = SosAlertPolicy(hasOpenAlert: false);
      expect(policy.shouldCreateAlert, isTrue);
      final Map<String, dynamic>? plan =
          policy.plan(userId: 'rider', rideId: 'ride-1');
      expect(plan, isNotNull);
      expect(plan!['user_id'], 'rider');
      expect(plan['request_id'], 'ride-1');
      expect(plan['kind'], 'sos');
      expect(plan['status'], 'open');
    });

    test('a second SOS on the same ride plans nothing', () {
      final SosAlertPolicy policy = SosAlertPolicy(hasOpenAlert: true);
      expect(policy.shouldCreateAlert, isFalse);
      expect(policy.plan(userId: 'rider', rideId: 'ride-1'), isNull);
    });
  });
}
