@Tags(<String>['integration'])
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:tawsellni/core/config/app_config.dart';
import 'package:tawsellni/core/logic/tier_detector.dart';
import 'package:tawsellni/features/rides/data/ride_repository.dart';
import 'package:tawsellni/features/rides/data/supabase_ride_repository.dart';
import 'package:tawsellni/features/rides/domain/entities/ride_models.dart';
import 'package:tawsellni/features/rides/domain/ride_pricing.dart';
import 'package:tawsellni/features/rides/domain/ride_vehicles.dart';

import 'support/live_backend.dart';

/// G3 / DEBT-031 — SOS end to end on real sessions.
///
/// What the app claims: pressing SOS flags the ride *and* puts one row in the
/// responder queue; the rider then watches that row for «جاري الاستجابة».
/// `SosAlertPolicy` covered the decision in a unit test, but nothing had ever
/// inserted the row into a live database, and the queue screen does not exist
/// yet — the admin half is exercised here as a second, real session instead of a
/// screen, which is exactly what the responder would do (an `UPDATE` allowed by
/// the `admins handle alerts` policy).
void main() {
  final bool live = liveEnabled;
  late SupabaseRideRepository repo;
  late String riderId;
  late SupabaseClient adminClient;

  const RidePlace from = RidePlace(label: 'المعادي', lat: 30.0444, lng: 31.2357);
  const RidePlace to = RidePlace(label: 'مدينة نصر', lat: 30.0511, lng: 31.3656);

  setUpAll(() async {
    if (!live) return;
    final User rider = await signInTestUser(riderEmail);
    riderId = rider.id;
    repo = SupabaseRideRepository(client: Supabase.instance.client, userId: riderId);
  });

  tearDownAll(() async {
    if (!live) return;
    await signOutTestUser();
  });

  /// A ride the rider owns, with a real quote — SOS is only meaningful on a live
  /// ride, and `requests` has no default for the price columns.
  Future<String> placeRide() async {
    // A card the way the screen builds one: from a panel row, not from a list
    // written in the app.
    final RideVehicle vehicle = RideVehicle(
      key: 'private',
      label: 'ملاكي',
      description: '',
      icon: vehicleIcon('private'),
      baseFare: 12,
      perKm: 6.5,
    );
    final RideQuote quote = const RidePricingCalculator().quote(
      vehicle: vehicle,
      distanceKm: distanceKm(from.asLocation, to.asLocation),
      tier: RideTier.intra,
    );
    final Ride ride = await repo.requestRide(
      RideBookingDraft(
        from: from,
        to: to,
        vehicleKey: vehicle.key,
        vehicleLabel: vehicle.label,
        paymentMethod: 'cash',
        quote: quote,
      ),
    );
    return ride.id;
  }

  test(
    'SOS writes a queued alert and flags the ride',
    () async {
      final String rideId = await placeRide();
      await repo.triggerSos(rideId);

      final List<Map<String, dynamic>> alerts = await Supabase.instance.client
          .from('emergency_alerts')
          .select('id, user_id, request_id, kind, status')
          .eq('request_id', rideId);
      expect(alerts, hasLength(1));
      expect(alerts.single['user_id'], riderId);
      expect(alerts.single['kind'], 'sos');
      expect(alerts.single['status'], 'open');

      final Map<String, dynamic>? request = await Supabase.instance.client
          .from('requests')
          .select('sos_triggered_at')
          .eq('id', rideId)
          .maybeSingle();
      expect(request?['sos_triggered_at'], isNotNull);

      // A second press must not fill the queue (SosAlertPolicy, live).
      await repo.triggerSos(rideId);
      final List<Map<String, dynamic>> again = await Supabase.instance.client
          .from('emergency_alerts')
          .select('id')
          .eq('request_id', rideId);
      expect(again, hasLength(1));

      // Leave staging clean: cancelling the ride is the rider's own action.
      await repo.cancelRide(rideId, reason: 'integration test cleanup');
    },
    skip: live ? null : liveSkip,
  );

  test(
    'a responder update reaches the rider stream',
    () async {
      final String rideId = await placeRide();
      await repo.triggerSos(rideId);

      // The rider's watch: the same `stream()` the tracking screen would use.
      final Stream<List<Map<String, dynamic>>> alerts = Supabase.instance.client
          .from('emergency_alerts')
          .stream(primaryKey: <String>['id'])
          .eq('request_id', rideId);

      // `emergency_alert_status` (0020) has no «responding»: the responder
      // vocabulary is open → acknowledged → resolved | false_alarm, so the
      // «جاري الاستجابة» state the UI shows is `acknowledged` on the wire.
      final Completer<String> responded = Completer<String>();
      final StreamSubscription<List<Map<String, dynamic>>> sub = alerts.listen(
        (List<Map<String, dynamic>> rows) {
          for (final Map<String, dynamic> row in rows) {
            if (row['status'] == 'acknowledged' && !responded.isCompleted) {
              responded.complete('acknowledged');
            }
          }
        },
      );

      // The responder: a separate client with the admin session, because one
      // Supabase instance can only hold one auth session at a time.
      adminClient = SupabaseClient(AppConfig.supabaseUrl, AppConfig.supabaseAnonKey);
      await adminClient.auth.signInWithPassword(email: adminEmail, password: testPassword);
      await adminClient
          .from('emergency_alerts')
          .update(<String, dynamic>{
            'status': 'acknowledged',
            'acknowledged_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('request_id', rideId);

      final String status = await responded.future.timeout(
        const Duration(seconds: 20),
        onTimeout: () => 'timeout',
      );
      await sub.cancel();
      await adminClient.auth.signOut();

      expect(status, 'acknowledged');

      // And the responder can close it — the end of the SOS lifecycle.
      await adminClient
          .from('emergency_alerts')
          .update(<String, dynamic>{
            'status': 'resolved',
            'resolved_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('request_id', rideId);
      await repo.cancelRide(rideId, reason: 'integration test cleanup');
    },
    skip: live ? null : liveSkip,
  );
}
