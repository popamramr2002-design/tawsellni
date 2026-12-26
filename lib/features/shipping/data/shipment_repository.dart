import 'package:material_ui/material_ui.dart' show immutable;

import '../../../core/logic/tier_detector.dart';
import '../../rides/domain/entities/ride_models.dart';
import '../domain/entities/shipment_models.dart';
import '../domain/ship_pricing.dart';
import '../../captain/domain/dismissals.dart';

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
    this.packageDescription = '',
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

  /// What the parcel is, in the sender's words. Written once, at booking, onto
  /// `shipments.package_description`, because the captain decides on the parcel
  /// before he accepts and the card reads that row.
  final String packageDescription;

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

  /// The parcels this account *sent*: every status, newest first.
  ///
  /// `watchMyShipments` answers a different question — it filters
  /// `carrier_id = me`, which is the courier's list. The person who booked the
  /// parcel is the sender, so nothing there ever matched him and «طلباتي»
  /// showed an empty screen while his parcel sat pending in the panel.
  Stream<List<Shipment>> watchSentShipments();

  /// Locks an available parcel to the signed-in captain (RPC 0054).
  Future<ShipmentActionOutcome> acceptShipment(String shipmentId);

  /// Puts one parcel away for this captain and keeps it away.
  ///
  /// A parcel belongs to every captain until one takes it, so this records the
  /// captain's own "not this one" — `shipment_dismissals` (see the migration) —
  /// and the auction feed leaves it out from then on. The parcel stays live for
  /// the sender and every other captain, and the dismissal lapses when the
  /// sender changes the parcel.
  Future<void> dismissShipment(
    String shipmentId, {
    DismissalSource source = DismissalSource.putAway,
  });

  /// Takes the record back when the courier changes his mind in the undo he is
  /// offered in the same second. A refusal he took back is not a refusal.
  Future<void> undismissShipment(String shipmentId);

  /// The courier's cancel (RPC 20270164), one call with three outcomes:
  ///
  /// * before pickup — the parcel goes straight back to the pool, and a wallet
  ///   parcel he paid for is refunded;
  /// * after pickup and paid — it becomes a return: the parcel goes back to the
  ///   sender, and the money comes back when the sender confirms;
  /// * after pickup and unpaid — the order closes and he is charged its value.
  ///
  /// The caller reads [ShipmentActionOutcome.mode] to say which happened.
  /// The reasons the admin owns, for the cancel sheet's second step.
  Future<List<ShipmentReturnReason>> returnReasons();

  Future<ShipmentActionOutcome> cancelAsCourier(
    String shipmentId, {
    String route = 'return',
    String? reason,
  });

  /// The sender confirms the returned parcel is back in his hands (RPC 20270164).
  /// The parcel returns to the pool and the courier is refunded in full.
  Future<ShipmentActionOutcome> confirmReturn(String shipmentId);

  /// Marks an assigned parcel as picked up by the captain.
  Future<ShipmentActionOutcome> pickupShipment(String shipmentId);

  /// «في الطريق»: picked_up → in_transit. The courier says he is moving.
  Future<ShipmentActionOutcome> markInTransit(String shipmentId);

  /// «قربت أوصل»: in_transit → out_for_delivery. The last stage before the door.
  Future<ShipmentActionOutcome> markOutForDelivery(String shipmentId);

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
    this.mode,
    this.refunded,
    this.charged,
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

  /// What the cancel actually did: `released` (back to the pool), `return`
  /// (waiting for the sender) or `charged` (closed, and he owes the value).
  final String? mode;
  final double? refunded;
  final double? charged;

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
        mode: json['mode'] == null ? null : '${json['mode']}',
        refunded: _num(json['refunded']),
        charged: _num(json['charged']),
      );

  static double? _num(Object? value) {
    if (value is num) return value.toDouble();
    return double.tryParse('$value');
  }
}
