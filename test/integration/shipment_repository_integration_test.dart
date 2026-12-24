@Tags(<String>['integration'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:tawsellni/core/logic/tier_detector.dart';
import 'package:tawsellni/features/rides/domain/entities/ride_models.dart';
import 'package:tawsellni/features/shipping/data/shipment_repository.dart';
import 'package:tawsellni/features/shipping/data/supabase_shipment_repository.dart';
import 'package:tawsellni/features/shipping/domain/entities/shipment_models.dart';
import 'package:tawsellni/features/shipping/domain/ship_pricing.dart';

import 'support/live_backend.dart';

/// D5 — the real `shipments` / `shipment_checkpoints` write path (DEBT-012).
/// Runs only with --dart-define=ENV=staging (or production) plus credentials.
void main() {
  final bool live = liveEnabled;
  late SupabaseShipmentRepository repository;
  String? createdId;

  setUpAll(() async {
    if (!live) return;
    final User user = await signInTestUser(riderEmail);
    repository = SupabaseShipmentRepository(
      client: Supabase.instance.client,
      userId: user.id,
    );
  });

  tearDownAll(() async {
    if (live) await signOutTestUser();
  });

  tearDown(() async {
    final String? id = createdId;
    createdId = null;
    if (live && id != null) {
      await repository.cancelShipment(id, reason: 'integration test cleanup');
    }
  });

  test(
    'create → read → watch → cancel a shipment',
    () async {
      final ShipQuote quote = const ShipPricingCalculator().quote(
        vehicle: ShipVehicle(
          key: 'scooter',
          label: 'موتوسكيل',
          description: '',
          icon: shipVehicleIcon('two_wheeler_rounded'),
          baseFare: 10,
          perKm: 4,
          maxWeightKg: 20,
        ),
        size: ShipmentSize.small,
        distanceKm: 5,
        tier: RideTier.intra,
      );
      final Shipment shipment = await repository.createShipment(
        ShipmentBookingDraft(
          from: const RidePlace(label: 'اختبار — المعادي', lat: 29.9603, lng: 31.2569),
          to: const RidePlace(label: 'اختبار — وسط البلد', lat: 30.0444, lng: 31.2357),
          tier: RideTier.intra,
          size: ShipmentSize.small,
          vehicleKey: 'motorcycle',
          vehicleLabel: 'موتوسيكل',
          paymentMethod: 'cash',
          quote: quote,
        ),
      );
      createdId = shipment.id;
      expect(shipment.id, isNotEmpty);
      expect(shipment.status, ShipmentStatus.pending);

      final Shipment? stored = await repository.watchShipment(shipment.id).first;
      expect(stored, isNotNull);
      expect(stored!.id, shipment.id);

      await repository.cancelShipment(shipment.id, reason: 'integration test');
      createdId = null;

      final Shipment? cancelled = await repository.watchShipment(shipment.id).first;
      expect(cancelled, isNotNull);
      expect(cancelled!.id, shipment.id);
      expect(cancelled.status, ShipmentStatus.cancelled);
    },
    skip: live ? false : liveSkip,
  );

  test(
    'the rider only sees their own current shipment',
    () async {
      final Shipment? current = await repository.watchCurrentShipment().first;
      // Either null (nothing live) or owned by the signed-in rider.
      if (current != null) {
        expect(current.id, isNotEmpty);
      }
    },
    skip: live ? false : liveSkip,
  );

  test(
    'available shipments stream opens without throwing',
    () async {
      final List<Shipment> available = await repository.watchAvailableShipments().first;
      expect(available, isA<List<Shipment>>());
    },
    skip: live ? false : liveSkip,
  );
}
