import 'package:material_ui/material_ui.dart';

import '../../../core/logic/tier_detector.dart';

/// One selectable vehicle card on the booking screen.
///
/// The list is built from [getVehicleFilter] (Step 5), so the tier decides the
/// keys and this catalog only supplies the copy and the fare inputs. A key that
/// the catalog does not know still renders, using the key itself as the label.
@immutable
class RideVehicle {
  const RideVehicle({
    required this.key,
    required this.label,
    required this.description,
    required this.icon,
    this.baseFare = 8,
    this.perKm = 6,
    this.etaMinutes = 8,
    this.minFare = 0,
  });

  /// `vehicles.type` value (`private`, `van`, `scooter`, `tricycle`, `bus`).
  final String key;
  final String label;
  final String description;
  final IconData icon;
  final double baseFare;
  final double perKm;
  final int etaMinutes;

  /// The least the rider pays for this vehicle, from the `service_types` scope
  /// row the admin priced. Read and carried, not applied yet: a floor raises the
  /// price of very short trips, which is the operator's decision.
  final double minFare;

  /// The same card with the fare the admin saved (`vehicle_details` or the
  /// `service_types` scope row). Only `VehicleFareResolver` calls this; the
  /// literals above are the fallback for a database that has neither.
  RideVehicle withFare({
    required double baseFare,
    required double perKm,
    double minFare = 0,
    String? label,
    String? description,
  }) =>
      RideVehicle(
        key: key,
        label: label ?? this.label,
        description: description ?? this.description,
        icon: icon,
        baseFare: baseFare,
        perKm: perKm,
        etaMinutes: etaMinutes,
        minFare: minFare,
      );
}

class RideVehicleCatalog {
  const RideVehicleCatalog._();

  static const Map<String, RideVehicle> _all = <String, RideVehicle>{
    'private': RideVehicle(
      key: 'private',
      label: 'ملاكي',
      description: 'عربية ملاكي مكيّفة لأربعة أفراد',
      icon: Icons.local_taxi_rounded,
      baseFare: 10,
      perKm: 7,
      etaMinutes: 6,
    ),
    'scooter': RideVehicle(
      key: 'scooter',
      label: 'موتوسيكل',
      description: 'أسرع داخل الزحمة لراكب واحد',
      icon: Icons.two_wheeler_rounded,
      baseFare: 6,
      perKm: 4,
      etaMinutes: 4,
    ),
    'tricycle': RideVehicle(
      key: 'tricycle',
      label: 'توك توك',
      description: 'رخيص للرحلات القصيرة داخل الحي',
      icon: Icons.electric_rickshaw_rounded,
      baseFare: 5,
      perKm: 3.5,
      etaMinutes: 5,
    ),
    'van': RideVehicle(
      key: 'van',
      label: 'فان',
      description: 'سبعة أفراد مع مساحة للشنط',
      icon: Icons.airport_shuttle_rounded,
      baseFare: 16,
      perKm: 9,
      etaMinutes: 11,
    ),
    'bus': RideVehicle(
      key: 'bus',
      label: 'أتوبيس',
      description: 'رحلة جماعية بين المحافظات',
      icon: Icons.directions_bus_rounded,
      baseFare: 30,
      perKm: 4.5,
      etaMinutes: 25,
    ),
  };

  /// The cards for a tier, in [getVehicleFilter] order.
  static List<RideVehicle> forTier(RideTier tier) => <RideVehicle>[
        for (final String key in getVehicleFilter(tier))
          _all[key] ??
              RideVehicle(
                key: key,
                label: key,
                description: 'مركبة معتمدة',
                icon: Icons.directions_car_rounded,
              ),
      ];

  /// Every vehicle the catalog knows, keyed by `vehicles.type` value.
  static Map<String, RideVehicle> get all => _all;

  static RideVehicle? byKey(String key) => _all[key];
}
