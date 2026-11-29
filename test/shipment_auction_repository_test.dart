import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/logic/tier_detector.dart';
import 'package:tawsellni/features/rides/domain/entities/ride_models.dart';
import 'package:tawsellni/features/shipping/data/demo_shipment_repository.dart';
import 'package:tawsellni/features/shipping/data/shipment_repository.dart';
import 'package:tawsellni/features/shipping/domain/entities/shipment_models.dart';
import 'package:tawsellni/features/shipping/domain/ship_pricing.dart';

/// K2 — the auction lifecycle against the in-memory repository, which mirrors
/// the 0054 RPC contract (assign, pay, collect) without a network.
ShipmentBookingDraft draft({
  ShipmentPaymentChannel channel = ShipmentPaymentChannel.wallet,
  double total = 45,
}) =>
    ShipmentBookingDraft(
      from: const RidePlace(
        label: 'المعادي، القاهرة',
        lat: 29.9603,
        lng: 31.2569,
        governorateId: 'g-cairo',
        neighborhoodId: 'n-maadi',
      ),
      to: const RidePlace(
        label: 'شارع 9، المعادي',
        lat: 29.9580,
        lng: 31.2600,
        governorateId: 'g-cairo',
        neighborhoodId: 'n-maadi',
      ),
      tier: RideTier.intra,
      size: ShipmentSize.small,
      vehicleKey: 'bike',
      vehicleLabel: 'دراجة',
      paymentMethod: 'cash',
      quote: ShipQuote(
        sizeFee: 5,
        distanceFee: 15,
        addOnsFee: 20,
        codFee: 0,
        tierMultiplier: 1,
        serviceFee: 5,
        total: total,
        distanceKm: 0.4,
      ),
      addOnKeys: const <String>{'insurance', 'proof'},
      paymentChannel: channel,
    );

void main() {
  test('a wallet shipment enters the auction unpaid and unassigned', () async {
    final DemoShipmentRepository repository = DemoShipmentRepository();
    addTearDown(repository.dispose);

    final Shipment created = await repository.createShipment(draft());

    expect(created.carrierId, isEmpty);
    expect(created.carrier, isNull);
    expect(created.paymentChannel, ShipmentPaymentChannel.wallet);
    expect(created.paymentStatus, ShipmentPaymentStatus.pending);
    expect(created.codAmount, isNull);
  });

  test('a COD shipment starts as cod_to_carrier with the amount frozen', () async {
    final DemoShipmentRepository repository = DemoShipmentRepository();
    addTearDown(repository.dispose);

    final Shipment created =
        await repository.createShipment(draft(channel: ShipmentPaymentChannel.cod, total: 68));

    expect(created.paymentChannel, ShipmentPaymentChannel.cod);
    expect(created.paymentStatus, ShipmentPaymentStatus.codToCarrier);
    expect(created.codAmount, 68);
    expect(created.collectOnDelivery, 68);
  });

  test('the available feed only holds pending parcels with no carrier', () async {
    final DemoShipmentRepository repository = DemoShipmentRepository();
    addTearDown(repository.dispose);

    final List<Shipment> before = await repository.watchAvailableShipments().first;
    expect(before.map((Shipment s) => s.id), contains('demo-ship-intra-1'));
    expect(before.map((Shipment s) => s.id), isNot(contains('demo-ship-inter-1')));

    await repository.acceptShipment('demo-ship-intra-1');
    final List<Shipment> after = await repository.watchAvailableShipments().first;
    expect(after.map((Shipment s) => s.id), isNot(contains('demo-ship-intra-1')));
  });

  test('accepting assigns the carrier and pays a wallet parcel at once', () async {
    final DemoShipmentRepository repository = DemoShipmentRepository();
    addTearDown(repository.dispose);

    final ShipmentActionOutcome outcome =
        await repository.acceptShipment('demo-ship-intra-1');
    final Shipment assigned = repository.shipmentById('demo-ship-intra-1')!;

    expect(outcome.ok, isTrue);
    expect(outcome.paymentStatus, ShipmentPaymentStatus.paidToPlatform);
    expect(assigned.carrierId, isNotEmpty);
    expect(assigned.paymentStatus, ShipmentPaymentStatus.paidToPlatform);
    expect(assigned.assignedAt, isNotNull);
  });

  test('a second captain loses the race instead of double-assigning', () async {
    final DemoShipmentRepository repository = DemoShipmentRepository();
    addTearDown(repository.dispose);

    final ShipmentActionOutcome first = await repository.acceptShipment('demo-ship-intra-1');
    final ShipmentActionOutcome second = await repository.acceptShipment('demo-ship-intra-1');

    expect(first.ok, isTrue);
    expect(second.ok, isFalse);
    expect(second.alreadyTaken, isTrue);
    expect(repository.shipmentById('demo-ship-intra-1')?.paymentStatus,
        ShipmentPaymentStatus.paidToPlatform);
  });

  test('accepting an unknown id reports not-available', () async {
    final DemoShipmentRepository repository = DemoShipmentRepository();
    addTearDown(repository.dispose);

    final ShipmentActionOutcome outcome = await repository.acceptShipment('missing');
    expect(outcome.alreadyTaken, isTrue);
  });

  test('paying after the parcel is already paid is refused', () async {
    final DemoShipmentRepository repository = DemoShipmentRepository();
    addTearDown(repository.dispose);

    await repository.acceptShipment('demo-ship-intra-1');
    final ShipmentActionOutcome outcome =
        await repository.payShipment('demo-ship-intra-1');

    expect(outcome.ok, isFalse);
    expect(outcome.error, 'not_found_or_paid');
  });

  test('a COD parcel is not collected twice and a wallet one never', () async {
    final DemoShipmentRepository repository = DemoShipmentRepository();
    addTearDown(repository.dispose);

    final Shipment cod =
        await repository.createShipment(draft(channel: ShipmentPaymentChannel.cod));
    await repository.acceptShipment(cod.id);
    final ShipmentActionOutcome collected = await repository.collectCod(cod.id);
    final ShipmentActionOutcome again = await repository.collectCod(cod.id);
    final ShipmentActionOutcome wallet = await repository.collectCod('demo-ship-intra-1');

    expect(collected.ok, isTrue);
    expect(again.ok, isFalse);
    expect(wallet.ok, isFalse);
  });

  test('collecting COD delivers the parcel and books the 15% commission', () async {
    final DemoShipmentRepository repository = DemoShipmentRepository();
    addTearDown(repository.dispose);

    final Shipment cod =
        await repository.createShipment(draft(channel: ShipmentPaymentChannel.cod, total: 100));
    await repository.acceptShipment(cod.id);
    final ShipmentActionOutcome outcome = await repository.collectCod(cod.id);
    final Shipment delivered = repository.shipmentById(cod.id)!;

    expect(outcome.ok, isTrue);
    expect(outcome.codAmount, 100);
    expect(outcome.platformFee, 15);
    expect(delivered.status, ShipmentStatus.delivered);
    expect(delivered.paymentStatus, ShipmentPaymentStatus.codCollected);
    expect(delivered.codCollectedAt, isNotNull);
    expect(delivered.proofPhotoUrl, isNotNull);
  });

  test('accepting a COD parcel never reports it as paid to the platform', () async {
    final DemoShipmentRepository repository = DemoShipmentRepository();
    addTearDown(repository.dispose);

    final Shipment cod =
        await repository.createShipment(draft(channel: ShipmentPaymentChannel.cod));
    final ShipmentActionOutcome outcome = await repository.acceptShipment(cod.id);

    expect(outcome.ok, isTrue);
    expect(outcome.paymentStatus, ShipmentPaymentStatus.codToCarrier);
    expect(repository.shipmentById(cod.id)?.paymentStatus,
        ShipmentPaymentStatus.codToCarrier);
  });

  test('the feed stream pushes a new list after an acceptance', () async {
    final DemoShipmentRepository repository = DemoShipmentRepository();
    addTearDown(repository.dispose);

    final List<List<Shipment>> emissions = <List<Shipment>>[];
    final StreamSubscription<List<Shipment>> sub =
        repository.watchAvailableShipments().listen(emissions.add);
    addTearDown(sub.cancel);

    await Future<void>.delayed(const Duration(milliseconds: 10));
    await repository.acceptShipment('demo-ship-intra-1');
    await Future<void>.delayed(const Duration(milliseconds: 10));

    expect(emissions.first, isNotEmpty);
    expect(emissions.last, isEmpty);
  });
}
