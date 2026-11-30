import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/logic/tier_detector.dart';
import 'package:tawsellni/features/rides/domain/entities/ride_models.dart';
import 'package:tawsellni/features/shipping/data/demo_shipment_repository.dart';
import 'package:tawsellni/features/shipping/data/shipment_repository.dart';
import 'package:tawsellni/features/shipping/domain/entities/shipment_models.dart';
import 'package:tawsellni/features/shipping/domain/ship_pricing.dart';

/// Section 3 + Section 6 of the Alpha audit — the whole auction lifecycle,
/// including the two states the demo used to be unable to reach: a captain who
/// accepts without the balance, and the deadline sweep that returns the parcel to
/// the auction.
ShipmentBookingDraft walletDraft({double total = 68}) => ShipmentBookingDraft(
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
      paymentChannel: ShipmentPaymentChannel.wallet,
    );

void main() {
  late DemoShipmentRepository repository;

  setUp(() {
    repository = DemoShipmentRepository();
    addTearDown(repository.dispose);
  });

  group('a captain without the balance still wins the parcel', () {
    test('accepting leaves the parcel assigned but unpaid', () async {
      repository.walletBalance = 50;

      final ShipmentActionOutcome outcome =
          await repository.acceptShipment('demo-ship-intra-1');
      final Shipment assigned = repository.shipmentById('demo-ship-intra-1')!;

      expect(outcome.ok, isTrue, reason: 'the auction is about assignment, not payment');
      expect(outcome.paymentStatus, ShipmentPaymentStatus.pending);
      expect(outcome.amountDue, 68);
      expect(outcome.walletBalance, 50);
      expect(assigned.carrierId, isNotEmpty);
      expect(assigned.paymentStatus, ShipmentPaymentStatus.pending);
      expect(assigned.paymentDeadline, isNotNull);
      expect(assigned.awaitsWalletPayment, isTrue);
    });

    test('the deadline is now + shipment_payment_grace_minutes', () async {
      repository.walletBalance = 0;
      final DateTime before = DateTime.now();

      await repository.acceptShipment('demo-ship-intra-1');
      final DateTime deadline = repository.shipmentById('demo-ship-intra-1')!.paymentDeadline!;

      final double minutes = deadline.difference(before).inMilliseconds / 60000;
      expect(minutes, greaterThanOrEqualTo(29.9));
      expect(minutes, lessThanOrEqualTo(30.1));
    });

    test('changing the grace period changes the deadline', () async {
      repository
        ..walletBalance = 0
        ..graceMinutes = 60;
      final DateTime before = DateTime.now();

      await repository.acceptShipment('demo-ship-intra-1');
      final DateTime deadline = repository.shipmentById('demo-ship-intra-1')!.paymentDeadline!;

      final double minutes = deadline.difference(before).inMilliseconds / 60000;
      expect(minutes, greaterThanOrEqualTo(59.9));
      expect(minutes, lessThanOrEqualTo(60.1));
    });
  });

  group('paying after acceptance', () {
    test('a still-empty wallet is told it is short, and nothing is written', () async {
      repository.walletBalance = 50;
      await repository.acceptShipment('demo-ship-intra-1');

      final ShipmentActionOutcome outcome =
          await repository.payShipment('demo-ship-intra-1');

      expect(outcome.ok, isFalse);
      expect(outcome.insufficientBalance, isTrue);
      expect(outcome.amountDue, 68);
      expect(
        repository.shipmentById('demo-ship-intra-1')!.paymentStatus,
        ShipmentPaymentStatus.pending,
      );
      expect(repository.walletBalance, 50);
    });

    test('topping up and paying settles the parcel and clears the deadline', () async {
      repository.walletBalance = 50;
      await repository.acceptShipment('demo-ship-intra-1');

      repository.walletBalance = 150;
      final ShipmentActionOutcome outcome =
          await repository.payShipment('demo-ship-intra-1');
      final Shipment paid = repository.shipmentById('demo-ship-intra-1')!;

      expect(outcome.ok, isTrue);
      expect(outcome.paymentStatus, ShipmentPaymentStatus.paidToPlatform);
      expect(outcome.walletBalance, 82);
      expect(repository.walletBalance, 82);
      expect(paid.paymentStatus, ShipmentPaymentStatus.paidToPlatform);
      expect(paid.paymentDeadline, isNull);
      expect(paid.awaitsWalletPayment, isFalse);
    });

    test('a covered acceptance debits the fare immediately', () async {
      repository.walletBalance = 500;

      final ShipmentActionOutcome outcome =
          await repository.acceptShipment('demo-ship-intra-1');

      expect(outcome.paymentStatus, ShipmentPaymentStatus.paidToPlatform);
      expect(outcome.amountDue, 0);
      expect(repository.walletBalance, 432);
    });
  });

  group('the deadline sweep', () {
    test('an expired parcel loses its captain and returns to the auction', () async {
      repository.walletBalance = 0;
      await repository.acceptShipment('demo-ship-intra-1');
      final DateTime later = DateTime.now().add(const Duration(minutes: 31));

      final List<String> released = repository.expireUnpaid(now: later);
      final Shipment back = repository.shipmentById('demo-ship-intra-1')!;

      expect(released, <String>['demo-ship-intra-1']);
      expect(back.carrierId, isEmpty);
      expect(back.status, ShipmentStatus.pending);
      expect(back.paymentStatus, ShipmentPaymentStatus.pending);
      expect(back.paymentDeadline, isNull);
      expect(back.assignedAt, isNull);

      final List<Shipment> feed = await repository.watchAvailableShipments().first;
      expect(feed.map((Shipment s) => s.id), contains('demo-ship-intra-1'));
    });

    test('a parcel still inside its grace is left alone', () async {
      repository.walletBalance = 0;
      await repository.acceptShipment('demo-ship-intra-1');

      final List<String> released = repository.expireUnpaid(
        now: DateTime.now().add(const Duration(minutes: 5)),
      );

      expect(released, isEmpty);
      expect(repository.shipmentById('demo-ship-intra-1')!.carrierId, isNotEmpty);
    });

    test('a paid parcel is never swept', () async {
      repository.walletBalance = 500;
      await repository.acceptShipment('demo-ship-intra-1');

      final List<String> released = repository.expireUnpaid(
        now: DateTime.now().add(const Duration(days: 2)),
      );

      expect(released, isEmpty);
      expect(
        repository.shipmentById('demo-ship-intra-1')!.paymentStatus,
        ShipmentPaymentStatus.paidToPlatform,
      );
    });

    test('a second captain can take the released parcel', () async {
      repository.walletBalance = 0;
      await repository.acceptShipment('demo-ship-intra-1');
      repository.expireUnpaid(now: DateTime.now().add(const Duration(minutes: 31)));

      repository.walletBalance = 500;
      final ShipmentActionOutcome second =
          await repository.acceptShipment('demo-ship-intra-1');

      expect(second.ok, isTrue);
      expect(second.paymentStatus, ShipmentPaymentStatus.paidToPlatform);
    });
  });

  group('the full wallet journey', () {
    test('create → offered → accept → advance → delivered', () async {
      final Shipment created = await repository.createShipment(walletDraft(total: 45));
      expect(created.status, ShipmentStatus.pending);
      expect(created.carrierId, isEmpty);

      final List<Shipment> feed = await repository.watchAvailableShipments().first;
      expect(feed.map((Shipment s) => s.id), contains(created.id));

      final ShipmentActionOutcome accepted = await repository.acceptShipment(created.id);
      expect(accepted.ok, isTrue);
      expect(accepted.paymentStatus, ShipmentPaymentStatus.paidToPlatform);

      final Shipment assigned = repository.shipmentById(created.id)!;
      final int step = assigned.stepIndex;
      expect(step, greaterThanOrEqualTo(0));

      repository.advance(created.id);
      expect(repository.shipmentById(created.id)!.stepIndex, step + 1);

      // Walk the rest of the tier timeline.
      while (repository.shipmentById(created.id)!.status.isLive) {
        repository.advance(created.id);
      }
      final Shipment delivered = repository.shipmentById(created.id)!;
      expect(delivered.status, ShipmentStatus.delivered);
      expect(delivered.hasProof, isTrue);
      expect(await repository.watchCurrentShipment().first, isNull);
    });

    test('an intra delivery carries a photo but no signature', () async {
      await repository.createShipment(walletDraft(total: 45));
      await repository.acceptShipment('demo-ship-1');
      while (repository.shipmentById('demo-ship-1')!.status.isLive) {
        repository.advance('demo-ship-1');
      }
      final Shipment delivered = repository.shipmentById('demo-ship-1')!;

      expect(delivered.proofPhotoUrl, isNotNull);
      expect(delivered.proofSignatureUrl, isNull);
      expect(delivered.requiresSignature, isFalse);
    });

    test('cancelling returns the current shipment to null', () async {
      await repository.createShipment(walletDraft(total: 45));
      expect(await repository.watchCurrentShipment().first, isNotNull);

      await repository.cancelShipment('demo-ship-1', reason: 'غيّرت رأيي');

      expect(repository.shipmentById('demo-ship-1')!.status, ShipmentStatus.cancelled);
      expect(repository.shipmentById('demo-ship-1')!.notes, 'غيّرت رأيي');
      expect(await repository.watchCurrentShipment().first, isNull);
    });
  });
}
