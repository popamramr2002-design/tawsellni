@Tags(<String>['integration'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:tawsellni/features/rides/data/ride_repository.dart';
import 'package:tawsellni/features/rides/data/supabase_ride_repository.dart';
import 'package:tawsellni/features/rides/domain/entities/ride_models.dart';
import 'package:tawsellni/features/rides/domain/ride_pricing.dart';

import 'support/live_backend.dart';

/// D5 — the real `requests` / `trips` write path (DEBT-011). Written, never run
/// here: the environment has no Flutter SDK and no live backend session.
void main() {
  final bool live = liveEnabled;
  late SupabaseRideRepository repository;
  String? createdId;

  setUpAll(() async {
    if (!live) return;
    final User user = await signInTestUser(riderEmail);
    repository = SupabaseRideRepository(
      client: Supabase.instance.client,
      userId: user.id,
    );
  });

  tearDownAll(() async {
    if (live) await signOutTestUser();
  });

  tearDown(() async {
    // The rider policy has no hard delete, so cleanup is a cancel: the row
    // stays visible to the account (and to the admin) as cancelled.
    final String? id = createdId;
    createdId = null;
    if (live && id != null) {
      await repository.cancelRide(id, reason: 'integration test cleanup');
    }
  });

  test(
    'create → read → watch → cancel a ride request',
    () async {
      final Ride ride = await repository.requestRide(
        const RideBookingDraft(
          from: RidePlace(label: 'اختبار — المعادي', lat: 29.9603, lng: 31.2569),
          to: RidePlace(label: 'اختبار — وسط البلد', lat: 30.0444, lng: 31.2357),
          vehicleKey: 'private',
          vehicleLabel: 'ملاكي',
          paymentMethod: 'cash',
          quote: RideQuote(
            base: 80,
            surgeAmount: 0,
            tierMultiplier: 1,
            serviceFee: 3,
            total: 83,
            distanceKm: 6.2,
          ),
        ),
      );
      createdId = ride.id;
      expect(ride.id, isNotEmpty);
      expect(ride.status, isA<RideStatus>());

      final Ride? stored = await repository.watchRide(ride.id).first;
      expect(stored, isNotNull);
      expect(stored!.id, ride.id);

      await repository.cancelRide(ride.id, reason: 'integration test');
      createdId = null;

      final Ride? cancelled = await repository.watchRide(ride.id).first;
      expect(cancelled, isNotNull);
      expect(cancelled!.id, ride.id);
    },
    skip: live ? false : liveSkip,
  );

  test(
    'the governorate list is readable',
    () async {
      final List<Governorate> rows = await repository.governorates();
      expect(rows, isNotEmpty);
      expect(rows.first.id, isNotEmpty);
    },
    skip: live ? false : liveSkip,
  );
}
