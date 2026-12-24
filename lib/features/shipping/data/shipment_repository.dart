import 'package:material_ui/material_ui.dart' show immutable;

import '../../../core/logic/tier_detector.dart';
import '../../rides/domain/entities/ride_models.dart';
import '../domain/entities/shipment_models.dart';
import '../domain/ship_pricing.dart';

/// Everything the shipping form has collected when the rider taps «اطلب».
class ShipmentBookingDraft {
  const ShipmentBookingDraft({
    required this.from,
    required this.to,
    this.stops = const <RidePlace>[],
    required this.tier,
    required this.size,
    required this.vehicleKey,
    required this.vehicleLabel,
    required this.paymentMethod,
    required this.quote,
    this.addOnKeys = const <String>{},
    this.scheduledAt,
    this.senderName = '',
    this.senderPhone = '',
    this.recipientName = '',
    this.recipientPhone = '',
    this.building = '',
    this.apartment = '',
    this.floor = '',
    this.deliveryNotes = '',
    this.paymentChannel = ShipmentPaymentChannel.wallet,
    this.declaredValue = 0,
  });

  final RidePlace from;
  final RidePlace to;
  final List<RidePlace> stops;
  final RideTier tier;
  final ShipmentSize size;
  final String vehicleKey;
  final String vehicleLabel;
  final String paymentMethod;
  final ShipQuote quote;
  final Set<String> addOnKeys;
  final DateTime? scheduledAt;
  final String senderName;
  final String senderPhone;
  final String recipientName;
  final String recipientPhone;
  final String building;
  final String apartment;
  final String floor;
  final String deliveryNotes;

  /// Who settles the freight: the captain's wallet or the recipient on delivery.
  final ShipmentPaymentChannel paymentChannel;

  /// Declared value of the goods (for insurance), separate from the delivery fee.
  final double declaredValue;
}

/// Storage boundary of the two Step 7 screens.
///
/// Two implementations exist: [DemoShipmentRepository] (in memory, used without
/// Supabase credentials) and `SupabaseShipmentRepository` (`shipments` +
/// `shipment_checkpoints`, migration 0033).
abstract class ShipmentRepository {
  /// Live shipment used by the tracking screen.
  Stream<Shipment?> watchShipment(String shipmentId);

  /// The rider's newest live shipment, or `null` when nothing is moving.
  Stream<Shipment?> watchCurrentShipment();

  /// Creates the shipment row and returns what the app then tracks.
  Future<Shipment> createShipment(ShipmentBookingDraft draft);

  Future<void> cancelShipment(String shipmentId, {String? reason});

  /// The auction feed: `pending` parcels with no carrier, newest first.
  Stream<List<Shipment>> watchAvailableShipments();

  /// The parcels this courier is carrying right now: his own rows that are not
  /// delivered or cancelled, newest assignment first.
  ///
  /// The board's second half, and the reason an accepted parcel can leave the
  /// auction list: from the moment it is his, it lives here until it is closed.
  Stream<List<Shipment>> watchMyShipments();

  /// Locks an available parcel to the signed-in captain (RPC 0054).
  Future<ShipmentActionOutcome> acceptShipment(String shipmentId);

  /// Marks an assigned parcel as picked up by the captain.
  Future<ShipmentActionOutcome> pickupShipment(String shipmentId);

  /// Pays the freight value from the captain's wallet after a grace period.
  Future<ShipmentActionOutcome> payShipment(String shipmentId);

  /// Marks a COD parcel delivered and records the cash the captain collected.
  Future<ShipmentActionOutcome> collectCod(String shipmentId);

  /// Marks a wallet-paid parcel delivered (optionally with a proof photo URL).
  Future<ShipmentActionOutcome> deliverShipment(String shipmentId, {String? proofPhotoUrl});
}

/// What an auction RPC answered.
///
/// The SQL functions return `{success: true, …}` or `{error: code, …}` instead
/// of raising, so a race (two captains, one parcel) is a normal result the UI
/// can show rather than an exception the screen has to guess at.
@immutable
class ShipmentActionOutcome {
  const ShipmentActionOutcome({
    this.ok = false,
    this.error,
    this.message,
    this.paymentStatus,
    this.walletBalance,
    this.amountDue,
    this.graceUntil,
    this.codAmount,
    this.platformFee,
  });

  final bool ok;
  final String? error;
  final String? message;
  final ShipmentPaymentStatus? paymentStatus;
  final double? walletBalance;
  final double? amountDue;
  final DateTime? graceUntil;
  final double? codAmount;
  final double? platformFee;

  bool get insufficientBalance => error == 'insufficient_balance';
  bool get alreadyTaken => error == 'shipment_not_available';

  factory ShipmentActionOutcome.fromJson(Map<String, dynamic> json) => ShipmentActionOutcome(
        ok: json['success'] == true,
        error: json['error'] == null ? null : '${json['error']}',
        message: json['message'] == null ? null : '${json['message']}',
        paymentStatus:
            json['payment_status'] == null ? null : ShipmentPaymentStatusX.fromDb(json['payment_status']),
        // `captain_pay_shipment` answers `balance`/`required` when the balance
        // is short, while `captain_accept_shipment` answers
        // `wallet_balance`/`amount_due`; both shapes feed the same fields.
        walletBalance: _num(json['wallet_balance']) ?? _num(json['balance']),
        amountDue: _num(json['amount_due']) ?? _num(json['required']),
        graceUntil: json['grace_until'] == null
            ? null
            : DateTime.tryParse('${json['grace_until']}')?.toLocal(),
        codAmount: _num(json['cod_amount']),
        platformFee: _num(json['platform_fee']),
      );

  static double? _num(Object? value) {
    if (value is num) return value.toDouble();
    return double.tryParse('$value');
  }
}
