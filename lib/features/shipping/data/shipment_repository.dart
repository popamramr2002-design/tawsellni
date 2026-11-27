import '../../../core/logic/tier_detector.dart';
import '../../rides/domain/entities/ride_models.dart';
import '../domain/entities/shipment_models.dart';
import '../domain/ship_pricing.dart';

/// Everything the shipping form has collected when the rider taps «اطلب».
class ShipmentBookingDraft {
  const ShipmentBookingDraft({
    required this.from,
    required this.to,
    required this.tier,
    required this.size,
    required this.vehicleKey,
    required this.vehicleLabel,
    required this.paymentMethod,
    required this.quote,
    this.addOnKeys = const <String>{},
    this.scheduledAt,
  });

  final RidePlace from;
  final RidePlace to;
  final RideTier tier;
  final ShipmentSize size;
  final String vehicleKey;
  final String vehicleLabel;
  final String paymentMethod;
  final ShipQuote quote;
  final Set<String> addOnKeys;
  final DateTime? scheduledAt;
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
}
