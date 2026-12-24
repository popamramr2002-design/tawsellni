import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/logic/tier_detector.dart';
import 'package:tawsellni/features/rides/domain/entities/ride_models.dart';
import 'package:tawsellni/features/shipping/data/demo_shipment_repository.dart';
import 'package:tawsellni/features/shipping/data/shipment_repository.dart';
import 'package:tawsellni/features/shipping/domain/entities/shipment_models.dart';
import 'package:tawsellni/features/shipping/domain/ship_pricing.dart';

ShipmentBookingDraft _draft({
  RideTier tier = RideTier.intra,
  DateTime? scheduledAt,
  String senderName = '',
  String senderPhone = '',
  String recipientName = '',
  String recipientPhone = '',
  String building = '',
  String apartment = '',
  String floor = '',
  String deliveryNotes = '',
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
      tier: tier,
      size: ShipmentSize.small,
      vehicleKey: 'bike',
      vehicleLabel: 'دراجة',
      paymentMethod: 'cash',
      quote: const ShipQuote(
        sizeFee: 5,
        distanceFee: 15,
        addOnsFee: 20,
        codFee: 0,
        tierMultiplier: 1,
        serviceFee: 5,
        total: 45,
        distanceKm: 0.4,
      ),
      addOnKeys: const <String>{'insurance', 'proof'},
      scheduledAt: scheduledAt,
      senderName: senderName,
      senderPhone: senderPhone,
      recipientName: recipientName,
      recipientPhone: recipientPhone,
      building: building,
      apartment: apartment,
      floor: floor,
      deliveryNotes: deliveryNotes,
    );

void main() {
  test('seeds one intra pending parcel and one inter shipment in transit', () {
    final DemoShipmentRepository repository = DemoShipmentRepository();
    addTearDown(repository.dispose);

    expect(repository.all.length, 2);
    final Shipment intra = repository.shipmentById('demo-ship-intra-1')!;
    final Shipment inter = repository.shipmentById('demo-ship-inter-1')!;

    expect(intra.status, ShipmentStatus.pending);
    expect(intra.tier, RideTier.intra);
    expect(intra.carrier, isNull);

    expect(inter.status, ShipmentStatus.inTransit);
    expect(inter.tier, RideTier.inter);
    expect(inter.carrier?.name, 'محمود السيد');
    // The parcel's six stages since 20270168: a timeline that skipped the two
    // middle ones would hide them from the person waiting for the parcel.
    expect(inter.timeline.length, 6);
    expect(intra.timeline.length, 6);
  });

  test('watchShipment emits the current value first', () async {
    final DemoShipmentRepository repository = DemoShipmentRepository();
    addTearDown(repository.dispose);

    final Shipment? first = await repository.watchShipment('demo-ship-inter-1').first;
    expect(first?.status, ShipmentStatus.inTransit);
  });

  test('watchShipment emits null once for an unknown id', () async {
    final DemoShipmentRepository repository = DemoShipmentRepository();
    addTearDown(repository.dispose);

    final List<Shipment?> emitted = await repository
        .watchShipment('missing')
        .take(1)
        .toList();
    expect(emitted, <Shipment?>[null]);
  });

  test('watchShipment pushes the updated shipment', () async {
    final DemoShipmentRepository repository = DemoShipmentRepository();
    addTearDown(repository.dispose);

    final List<Shipment?> seen = <Shipment?>[];
    final StreamSubscription<Shipment?> sub =
        repository.watchShipment('demo-ship-intra-1').listen(seen.add);
    addTearDown(sub.cancel);

    await Future<void>.delayed(const Duration(milliseconds: 10));
    repository.advance('demo-ship-intra-1');
    await Future<void>.delayed(const Duration(milliseconds: 10));

    expect(seen.first?.status, ShipmentStatus.pending);
    expect(seen.last?.status, ShipmentStatus.assigned);
  });

  test('watchCurrentShipment returns the pending parcel', () async {
    final DemoShipmentRepository repository = DemoShipmentRepository();
    addTearDown(repository.dispose);

    final Shipment? current = await repository.watchCurrentShipment().first;
    expect(current?.id, 'demo-ship-intra-1');
  });

  test('createShipment makes it pending and the current one', () async {
    final DemoShipmentRepository repository = DemoShipmentRepository();
    addTearDown(repository.dispose);

    final Shipment created = await repository.createShipment(_draft());
    expect(created.status, ShipmentStatus.pending);
    expect(created.id, isNotEmpty);
    expect(repository.shipmentById(created.id)?.status, ShipmentStatus.pending);

    final Shipment? current = await repository.watchCurrentShipment().first;
    expect(current?.id, created.id);
  });

  test('createShipment keeps add-ons, schedule and payment', () async {
    final DateTime when = DateTime(2026, 12, 1, 9);
    final DemoShipmentRepository repository = DemoShipmentRepository();
    addTearDown(repository.dispose);

    final Shipment created = await repository.createShipment(_draft(scheduledAt: when));
    expect(created.addOnKeys, <String>['insurance', 'proof']);
    expect(created.scheduledAt, when);
    expect(created.paymentMethod, 'cash');
    expect(created.price, 45);
    expect(created.isScheduled, isTrue);
  });

  test('createShipment keeps the sender, recipient and detailed address', () async {
    final DemoShipmentRepository repository = DemoShipmentRepository();
    addTearDown(repository.dispose);

    final Shipment created = await repository.createShipment(
      _draft(
        senderName: 'أحمد علي',
        senderPhone: '01000000001',
        recipientName: 'منى حسن',
        recipientPhone: '01000000002',
        building: '12',
        apartment: '4',
        floor: '3',
        deliveryNotes: 'اتصل قبل الوصول',
      ),
    );

    expect(created.senderName, 'أحمد علي');
    expect(created.senderPhone, '01000000001');
    expect(created.recipientName, 'منى حسن');
    expect(created.recipientPhone, '01000000002');
    expect(created.building, '12');
    expect(created.apartment, '4');
    expect(created.floor, '3');
    expect(created.deliveryNotes, 'اتصل قبل الوصول');
  });

  test('cancelling a pending parcel clears the current shipment', () async {
    final DemoShipmentRepository repository = DemoShipmentRepository();
    addTearDown(repository.dispose);

    await repository.cancelShipment('demo-ship-intra-1', reason: 'ألغى العميل');
    final Shipment? cancelled = repository.shipmentById('demo-ship-intra-1');
    expect(cancelled?.status, ShipmentStatus.cancelled);
    expect(cancelled?.canCancel, isFalse);
    expect(cancelled?.notes, 'ألغى العميل');

    final Shipment? current = await repository.watchCurrentShipment().first;
    expect(current, isNull);
  });

  test('cancelling keeps no-op safety for an unknown id', () async {
    final DemoShipmentRepository repository = DemoShipmentRepository();
    addTearDown(repository.dispose);

    await repository.cancelShipment('missing');
    expect(repository.all.length, 2);
  });

  test('an intra parcel walks all six stages', () {
    final DemoShipmentRepository repository = DemoShipmentRepository();
    addTearDown(repository.dispose);

    const List<ShipmentStatus> expected = <ShipmentStatus>[
      ShipmentStatus.assigned,
      ShipmentStatus.pickedUp,
      ShipmentStatus.inTransit,
      ShipmentStatus.outForDelivery,
      ShipmentStatus.delivered,
    ];
    for (final ShipmentStatus status in expected) {
      repository.advance('demo-ship-intra-1');
      expect(repository.shipmentById('demo-ship-intra-1')?.status, status);
    }
  });

  test('freight walks the same six stages as a parcel', () {
    final DemoShipmentRepository repository = DemoShipmentRepository();
    addTearDown(repository.dispose);

    expect(
      repository.shipmentById('demo-ship-inter-1')!.timeline,
      <ShipmentStatus>[
        ShipmentStatus.pending,
        ShipmentStatus.assigned,
        ShipmentStatus.pickedUp,
        ShipmentStatus.inTransit,
        ShipmentStatus.outForDelivery,
        ShipmentStatus.delivered,
      ],
    );
    // The seeded freight is already at in_transit; two advances close it.
    repository.advance('demo-ship-inter-1');
    expect(repository.shipmentById('demo-ship-inter-1')?.status, ShipmentStatus.outForDelivery);
    repository.advance('demo-ship-inter-1');
    expect(repository.shipmentById('demo-ship-inter-1')?.status, ShipmentStatus.delivered);
  });

  test('a picked-up parcel walks in_transit and then out_for_delivery', () async {
    final DemoShipmentRepository repository = DemoShipmentRepository();
    addTearDown(repository.dispose);

    // advance: pending → assigned → picked_up (the timeline's first three steps)
    repository.advance('demo-ship-intra-1');
    repository.advance('demo-ship-intra-1');
    expect(repository.shipmentById('demo-ship-intra-1')?.status, ShipmentStatus.pickedUp);

    expect((await repository.markInTransit('demo-ship-intra-1')).ok, isTrue);
    expect(repository.shipmentById('demo-ship-intra-1')?.status, ShipmentStatus.inTransit);

    expect((await repository.markOutForDelivery('demo-ship-intra-1')).ok, isTrue);
    expect(repository.shipmentById('demo-ship-intra-1')?.status, ShipmentStatus.outForDelivery);
  });

  test('a stage cannot be skipped', () async {
    final DemoShipmentRepository repository = DemoShipmentRepository();
    addTearDown(repository.dispose);

    // Assigned, not picked up: out_for_delivery is two steps away and is refused.
    repository.advance('demo-ship-intra-1');
    final ShipmentActionOutcome skipped = await repository.markOutForDelivery('demo-ship-intra-1');
    expect(skipped.ok, isFalse);
    expect(skipped.error, 'invalid_status');
    expect(repository.shipmentById('demo-ship-intra-1')?.status, ShipmentStatus.assigned);
  });

  test('asking for the stage the parcel is already in succeeds without moving it', () async {
    final DemoShipmentRepository repository = DemoShipmentRepository();
    addTearDown(repository.dispose);

    repository.advance('demo-ship-intra-1');
    repository.advance('demo-ship-intra-1');
    await repository.markInTransit('demo-ship-intra-1');
    final DateTime first = repository.shipmentById('demo-ship-intra-1')!.transitions[ShipmentStatus.inTransit]!;

    expect((await repository.markInTransit('demo-ship-intra-1')).ok, isTrue);
    expect(repository.shipmentById('demo-ship-intra-1')?.status, ShipmentStatus.inTransit);
    expect(
      repository.shipmentById('demo-ship-intra-1')!.transitions[ShipmentStatus.inTransit],
      first,
    );
  });

  test('advancing a delivered shipment does nothing', () {
    final DemoShipmentRepository repository = DemoShipmentRepository();
    addTearDown(repository.dispose);

    for (int i = 0; i < 5; i++) {
      repository.advance('demo-ship-intra-1');
    }
    final Shipment delivered = repository.shipmentById('demo-ship-intra-1')!;
    expect(delivered.status, ShipmentStatus.delivered);
    expect(delivered.deliveredAt, isNotNull);
    repository.advance('demo-ship-intra-1');
    expect(repository.shipmentById('demo-ship-intra-1')?.status, ShipmentStatus.delivered);
  });

  test('delivery fills a photo for every tier and a signature only for freight', () {
    final DemoShipmentRepository repository = DemoShipmentRepository();
    addTearDown(repository.dispose);

    for (int i = 0; i < 5; i++) {
      repository.advance('demo-ship-intra-1');
    }
    final Shipment intra = repository.shipmentById('demo-ship-intra-1')!;
    expect(intra.proofPhotoUrl, isNotNull);
    expect(intra.proofSignatureUrl, isNull);
    expect(intra.requiresSignature, isFalse);

    for (int i = 0; i < 3; i++) {
      repository.advance('demo-ship-inter-1');
    }
    final Shipment inter = repository.shipmentById('demo-ship-inter-1')!;
    expect(inter.proofPhotoUrl, isNotNull);
    expect(inter.proofSignatureUrl, isNotNull);
    expect(inter.requiresSignature, isTrue);
  });

  test('the first advance assigns a carrier', () {
    final DemoShipmentRepository repository = DemoShipmentRepository();
    addTearDown(repository.dispose);

    expect(repository.shipmentById('demo-ship-intra-1')?.carrier, isNull);
    repository.advance('demo-ship-intra-1');
    expect(repository.shipmentById('demo-ship-intra-1')?.carrier?.name, 'محمود السيد');
  });

  test('the status mapping round-trips every database value', () {
    for (final ShipmentStatus status in ShipmentStatus.values) {
      expect(ShipmentStatusX.fromDb(status.dbValue), status);
    }
    expect(ShipmentStatusX.fromDb('unknown'), ShipmentStatus.pending);
  });
}
