import 'package:material_ui/material_ui.dart';

import '../../vehicles/domain/entities/vehicle_type.dart';

/// One selectable vehicle card on the booking screen.
///
/// Every field here is the panel's: the key, the name and the description come
/// from `vehicle_types`, the fare from that class's own row in
/// `service_vehicle_types`, and the order from the admin's `sort_order`. There
/// is no catalog of classes in this file and no fare written in it — a class the
/// admin did not put in this zone is not offered, and a class he added is.
@immutable
class RideVehicle {
  const RideVehicle({
    required this.key,
    required this.label,
    required this.description,
    required this.icon,
    required this.baseFare,
    required this.perKm,
    this.minFare = 0,
    this.fareKnown = true,
  });

  /// `vehicle_types.key` (`private`, `van`, `scooter`, `tricycle`, `quarter_ton`
  /// …). The keys are the panel's; nothing here enumerates them.
  final String key;
  final String label;
  final String description;
  final IconData icon;
  final double baseFare;
  final double perKm;

  /// The least the rider pays for this vehicle, from the class's own row.
  final double minFare;

  /// Whether this class has a fare of its own in this zone. When it does not,
  /// the card says so and cannot be booked: quoting another class's price is
  /// what made every class cost the same.
  final bool fareKnown;

  /// The card for one `service_vehicle_types` row, priced from that row.
  ///
  /// [baseFare], [perKm] and [minFare] are the values the resolver settled on;
  /// the card never falls back to a number written in the app.
  factory RideVehicle.fromOffer(
    ServiceVehicleType offer, {
    required IconData icon,
    required double baseFare,
    required double perKm,
    double minFare = 0,
    bool fareKnown = true,
  }) {
    return RideVehicle(
      key: offer.key,
      label: offer.label,
      description: offer.description,
      icon: icon,
      baseFare: baseFare,
      perKm: perKm,
      minFare: minFare,
      fareKnown: fareKnown,
    );
  }
}

/// The icon for a vehicle key. Icons are presentation, not data: the panel names
/// the class, the app draws it. An unknown key gets the neutral car, so a class
/// the admin adds tomorrow still renders.
const Map<String, IconData> kVehicleIcons = <String, IconData>{
  'private': Icons.local_taxi_rounded,
  'scooter': Icons.two_wheeler_rounded,
  'tricycle': Icons.electric_rickshaw_rounded,
  'van': Icons.airport_shuttle_rounded,
  'bus': Icons.directions_bus_rounded,
  'quarter_ton': Icons.local_shipping_rounded,
  'half_ton': Icons.local_shipping_rounded,
  'truck': Icons.fire_truck_rounded,
};

IconData vehicleIcon(String key) =>
    kVehicleIcons[key] ?? Icons.directions_car_rounded;
