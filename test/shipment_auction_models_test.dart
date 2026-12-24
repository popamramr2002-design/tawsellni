import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/logic/tier_detector.dart';
import 'package:tawsellni/features/shipping/data/shipment_repository.dart';
import 'package:tawsellni/features/shipping/domain/entities/shipment_models.dart';

/// K2 — the auction and settlement fields on the shipment model.
void main() {
  Shipment build({
    ShipmentPaymentStatus paymentStatus = ShipmentPaymentStatus.pending,
    ShipmentPaymentChannel? channel = ShipmentPaymentChannel.wallet,
    String carrierId = '',
    DateTime? deadline,
    double? codAmount,
    double price = 120,
  }) =>
      Shipment(
        id: 'ship-1',
        tier: RideTier.intra,
        price: price,
        carrierId: carrierId,
        paymentStatus: paymentStatus,
        paymentChannel: channel,
        paymentDeadline: deadline,
        codAmount: codAmount,
      );

  test('every payment status round-trips its database value', () {
    for (final ShipmentPaymentStatus status in ShipmentPaymentStatus.values) {
      expect(ShipmentPaymentStatusX.fromDb(status.dbValue), status, reason: status.dbValue);
    }
  });

  test('an unknown payment status degrades to pending', () {
    expect(ShipmentPaymentStatusX.fromDb('weird'), ShipmentPaymentStatus.pending);
    expect(ShipmentPaymentStatusX.fromDb(null), ShipmentPaymentStatus.pending);
  });

  test('awaitsPayment is only true while the captain still owes', () {
    expect(ShipmentPaymentStatus.pending.awaitsPayment, isTrue);
    expect(ShipmentPaymentStatus.paidToPlatform.awaitsPayment, isFalse);
    expect(ShipmentPaymentStatus.codToCarrier.awaitsPayment, isFalse);
    expect(ShipmentPaymentStatus.codCollected.awaitsPayment, isFalse);
  });

  test('cod states are the two cash-on-delivery ones', () {
    expect(ShipmentPaymentStatus.codToCarrier.isCod, isTrue);
    expect(ShipmentPaymentStatus.codCollected.isCod, isTrue);
    expect(ShipmentPaymentStatus.pending.isCod, isFalse);
    expect(ShipmentPaymentStatus.paidToPlatform.isCod, isFalse);
  });

  test('the payment channel parses both values and rejects the rest', () {
    expect(ShipmentPaymentChannelX.fromDb('wallet'), ShipmentPaymentChannel.wallet);
    expect(ShipmentPaymentChannelX.fromDb('cod'), ShipmentPaymentChannel.cod);
    expect(ShipmentPaymentChannelX.fromDb('prepaid'), isNull);
    expect(ShipmentPaymentChannelX.fromDb(null), isNull);
  });

  test('a new shipment starts unassigned and pending', () {
    final Shipment shipment = build();
    expect(shipment.carrierId, isEmpty);
    expect(shipment.assignedAt, isNull);
    expect(shipment.paymentStatus, ShipmentPaymentStatus.pending);
    expect(shipment.paymentChannel, ShipmentPaymentChannel.wallet);
  });

  test('the captain is recognised by carrier id', () {
    final Shipment shipment = build(carrierId: 'captain-9');
    expect(shipment.isCarriedBy('captain-9'), isTrue);
    expect(shipment.isCarriedBy('captain-10'), isFalse);
    expect(shipment.isCarriedBy(null), isFalse);
  });

  test('awaitsWalletPayment needs both the pending state and the wallet channel', () {
    expect(build().awaitsWalletPayment, isTrue);
    expect(build(channel: ShipmentPaymentChannel.cod).awaitsWalletPayment, isFalse);
    expect(
      build(paymentStatus: ShipmentPaymentStatus.paidToPlatform).awaitsWalletPayment,
      isFalse,
    );
  });

  test('collectOnDelivery falls back to the price', () {
    expect(build(codAmount: 90).collectOnDelivery, 90);
    expect(build().collectOnDelivery, 120);
  });

  test('copyWith carries the auction fields', () {
    final DateTime when = DateTime(2026, 12, 1, 10, 30);
    final Shipment updated = build().copyWith(
      carrierId: 'captain-1',
      assignedAt: when,
      paymentStatus: ShipmentPaymentStatus.paidToPlatform,
      paymentChannel: ShipmentPaymentChannel.cod,
      paymentDeadline: when,
      codAmount: 55,
      platformFee: 8.25,
      codCollectedAt: when,
    );

    expect(updated.carrierId, 'captain-1');
    expect(updated.assignedAt, when);
    expect(updated.paymentStatus, ShipmentPaymentStatus.paidToPlatform);
    expect(updated.paymentChannel, ShipmentPaymentChannel.cod);
    expect(updated.paymentDeadline, when);
    expect(updated.codAmount, 55);
    expect(updated.platformFee, 8.25);
    expect(updated.codCollectedAt, when);
  });

  test('copyWith without the new fields keeps them', () {
    final DateTime when = DateTime(2026, 12, 1);
    final Shipment base = build(
      carrierId: 'captain-1',
      deadline: when,
      codAmount: 30,
      paymentStatus: ShipmentPaymentStatus.codToCarrier,
    );
    final Shipment unchanged = base.copyWith(notes: 'ملاحظة');

    expect(unchanged.carrierId, 'captain-1');
    expect(unchanged.paymentDeadline, when);
    expect(unchanged.codAmount, 30);
    expect(unchanged.paymentStatus, ShipmentPaymentStatus.codToCarrier);
  });

  test('`assigned` is a stage of its own on the timeline', () {
    // 0054 introduces `assigned`, and it is what `captain_accept_shipment`
    // writes. Mapping it onto `pending` is what made an accepted parcel look
    // like it was still waiting for a courier.
    expect(ShipmentStatusX.fromDb('assigned'), ShipmentStatus.assigned);
    expect(
      ShipmentTimeline.forTier(RideTier.intra),
      <ShipmentStatus>[
        ShipmentStatus.pending,
        ShipmentStatus.assigned,
        ShipmentStatus.pickedUp,
        ShipmentStatus.inTransit,
        ShipmentStatus.outForDelivery,
        ShipmentStatus.delivered,
      ],
    );
    // in_transit is a real step now that 20270168 writes it: index 3, after
    // picked_up and before out_for_delivery.
    expect(ShipmentTimeline.indexOf(ShipmentStatus.inTransit, RideTier.intra), 3);
    expect(ShipmentTimeline.indexOf(ShipmentStatus.outForDelivery, RideTier.intra), 4);
  });

  test('an RPC success fills payment_status, balance and cod amount', () {
    final ShipmentActionOutcome outcome = ShipmentActionOutcome.fromJson(const <String, dynamic>{
      'success': true,
      'payment_status': 'cod_to_carrier',
      'wallet_balance': 0,
      'amount_due': 0,
      'cod_amount': 68,
      'grace_until': null,
    });

    expect(outcome.ok, isTrue);
    expect(outcome.paymentStatus, ShipmentPaymentStatus.codToCarrier);
    expect(outcome.walletBalance, 0);
    expect(outcome.codAmount, 68);
    expect(outcome.graceUntil, isNull);
  });

  test('a lost race is a normal error result, not an exception', () {
    final ShipmentActionOutcome outcome = ShipmentActionOutcome.fromJson(const <String, dynamic>{
      'error': 'shipment_not_available',
      'message': 'الشحنة غير متاحة أو تم إسنادها بالفعل',
    });

    expect(outcome.ok, isFalse);
    expect(outcome.alreadyTaken, isTrue);
    expect(outcome.message, contains('تم إسنادها'));
  });

  test('an insufficient balance carries the numbers the UI needs', () {
    final ShipmentActionOutcome outcome = ShipmentActionOutcome.fromJson(const <String, dynamic>{
      'error': 'insufficient_balance',
      'balance': '40.50',
      'required': 120,
    });

    expect(outcome.insufficientBalance, isTrue);
    expect(outcome.walletBalance, 40.5);
    // `required` maps onto amountDue so the banner can say how much is missing.
    expect(outcome.amountDue, 120);
  });

  test('a grace deadline is parsed into local time', () {
    final ShipmentActionOutcome outcome = ShipmentActionOutcome.fromJson(const <String, dynamic>{
      'success': true,
      'payment_status': 'pending',
      'grace_until': '2026-12-01T10:30:00Z',
      'amount_due': 80,
    });

    expect(outcome.graceUntil, isNotNull);
    expect(outcome.graceUntil!.isUtc, isFalse);
    expect(outcome.amountDue, 80);
  });
}
