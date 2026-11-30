import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/logic/tier_detector.dart';
import 'package:tawsellni/features/rides/domain/entities/ride_models.dart';
import 'package:tawsellni/features/shipping/data/demo_shipment_repository.dart';
import 'package:tawsellni/features/shipping/data/shipment_repository.dart';
import 'package:tawsellni/features/shipping/domain/entities/shipment_models.dart';
import 'package:tawsellni/features/shipping/domain/ship_pricing.dart';

/// Section 3 + Section 6 — «الدفع عند الاستلام» from booking to commission.
///
/// The rule the whole flow exists to protect: the rider's parcel is never paid
/// from the captain's wallet, and the only money that moves is the platform fee
/// taken when the captain hands the parcel over and collects the cash.
ShipmentBookingDraft codDraft({double total = 100, String method = 'cash'}) =>
    ShipmentBookingDraft(
      from: const RidePlace(
        label: 'المعادي، القاهرة',
        lat: 29.9603,
        lng: 31.2569,
        governorateId: 'g-cairo',
        neighborhoodId: 'n-maadi',
      ),
      to: const RidePlace(
        label: 'مدينة نصر، القاهرة',
        lat: 30.0511,
        lng: 31.3437,
        governorateId: 'g-cairo',
        neighborhoodId: 'n-asr',
      ),
      tier: RideTier.inter,
      size: ShipmentSize.medium,
      vehicleKey: 'dyna',
      vehicleLabel: 'دينا',
      paymentMethod: method,
      quote: ShipQuote(
        sizeFee: 30,
        distanceFee: 50,
        addOnsFee: 10,
        codFee: 0,
        tierMultiplier: 1.4,
        serviceFee: 5,
        total: total,
        distanceKm: 12,
      ),
      addOnKeys: const <String>{'cod', 'insurance'},
      paymentChannel: ShipmentPaymentChannel.cod,
    );

void main() {
  late DemoShipmentRepository repository;

  setUp(() {
    repository = DemoShipmentRepository();
    addTearDown(repository.dispose);
  });

  test('a COD parcel freezes the amount and asks the captain for nothing', () async {
    final Shipment created = await repository.createShipment(codDraft(total: 100));

    expect(created.paymentChannel, ShipmentPaymentChannel.cod);
    expect(created.paymentStatus, ShipmentPaymentStatus.codToCarrier);
    expect(created.codAmount, 100);
    expect(created.collectOnDelivery, 100);
    expect(created.paymentMethod, 'cash');
  });

  test('accepting a COD parcel does not touch the wallet', () async {
    repository.walletBalance = 500;
    final Shipment created = await repository.createShipment(codDraft(total: 100));

    final ShipmentActionOutcome outcome = await repository.acceptShipment(created.id);

    expect(outcome.ok, isTrue);
    expect(outcome.paymentStatus, ShipmentPaymentStatus.codToCarrier);
    expect(outcome.amountDue, 0);
    expect(outcome.walletBalance, 500);
    expect(repository.walletBalance, 500);
    expect(repository.shipmentById(created.id)!.paymentDeadline, isNull);
  });

  test('collecting at the default 15% books a fifteeen-pound fee', () async {
    repository.walletBalance = 500;
    final Shipment created = await repository.createShipment(codDraft(total: 100));
    await repository.acceptShipment(created.id);

    final ShipmentActionOutcome outcome = await repository.collectCod(created.id);

    expect(outcome.ok, isTrue);
    expect(outcome.codAmount, 100);
    expect(outcome.platformFee, 15);
    expect(outcome.walletBalance, 485);
    expect(repository.walletBalance, 485);
  });

  test('the platform fee follows shipment_platform_fee_percent', () async {
    repository
      ..walletBalance = 500
      ..platformFeePercent = 20;
    final Shipment created = await repository.createShipment(codDraft(total: 100));
    await repository.acceptShipment(created.id);

    final ShipmentActionOutcome outcome = await repository.collectCod(created.id);

    expect(outcome.platformFee, 20);
    expect(repository.walletBalance, 480);
  });

  test('a zero-percent platform fee charges nothing', () async {
    repository
      ..walletBalance = 500
      ..platformFeePercent = 0;
    final Shipment created = await repository.createShipment(codDraft(total: 100));
    await repository.acceptShipment(created.id);

    final ShipmentActionOutcome outcome = await repository.collectCod(created.id);

    expect(outcome.platformFee, 0);
    expect(repository.walletBalance, 500);
  });

  test('collecting delivers the parcel with a proof photo', () async {
    final Shipment created = await repository.createShipment(codDraft(total: 100));
    await repository.acceptShipment(created.id);

    await repository.collectCod(created.id);
    final Shipment delivered = repository.shipmentById(created.id)!;

    expect(delivered.status, ShipmentStatus.delivered);
    expect(delivered.paymentStatus, ShipmentPaymentStatus.codCollected);
    expect(delivered.codCollectedAt, isNotNull);
    expect(delivered.deliveredAt, isNotNull);
    expect(delivered.proofPhotoUrl, isNotNull);
    expect(repository.shipmentById(created.id)!.paymentStatus.isCod, isTrue);
  });

  test('the same COD parcel cannot be collected twice', () async {
    final Shipment created = await repository.createShipment(codDraft(total: 100));
    await repository.acceptShipment(created.id);
    await repository.collectCod(created.id);

    final ShipmentActionOutcome again = await repository.collectCod(created.id);

    expect(again.ok, isFalse);
    expect(again.error, 'not_cod_or_not_yours');
  });

  test('a COD parcel is never settled from the wallet', () async {
    repository.walletBalance = 500;
    final Shipment created = await repository.createShipment(codDraft(total: 100));
    await repository.acceptShipment(created.id);

    final ShipmentActionOutcome paid = await repository.payShipment(created.id);

    expect(paid.ok, isFalse);
    expect(paid.error, 'not_found_or_paid');
    expect(repository.walletBalance, 500);
    expect(
      repository.shipmentById(created.id)!.paymentStatus,
      ShipmentPaymentStatus.codToCarrier,
    );
  });

  test('an unpaid COD parcel is never swept by the deadline check', () async {
    final Shipment created = await repository.createShipment(codDraft(total: 100));
    await repository.acceptShipment(created.id);

    final List<String> released =
        repository.expireUnpaid(now: DateTime.now().add(const Duration(days: 3)));

    expect(released, isEmpty);
    expect(repository.shipmentById(created.id)!.carrierId, isNotEmpty);
  });

  test('the rider may still choose a card method for a COD parcel', () async {
    // The settlement channel (cod) and the rider's method code are independent:
    // the dashboard enabling «فيزا» must not be blocked by choosing COD.
    final Shipment created = await repository.createShipment(codDraft(method: 'visa'));

    expect(created.paymentMethod, 'visa');
    expect(created.paymentChannel, ShipmentPaymentChannel.cod);
    expect(created.codAmount, 100);
  });
}
