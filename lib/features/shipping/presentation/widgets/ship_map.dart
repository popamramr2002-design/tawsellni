import 'package:material_ui/material_ui.dart';

import '../../../rides/domain/entities/ride_models.dart';
import '../../../rides/presentation/widgets/ride_map.dart';
import '../../domain/entities/shipment_models.dart';

/// The shipment map.
///
/// Freight moves along the same route shape as a ride, so this is a thin layer
/// over [RideMap]: the carrier is handed over as a captain position and the
/// marker is a truck instead of a taxi. The OpenStreetMap / schematic fallback
/// switch (`mapTilesEnabledProvider`) therefore applies to shipping unchanged.
class ShipMap extends StatelessWidget {
  const ShipMap({
    super.key,
    required this.from,
    required this.to,
    this.carrier,
    this.height = 240,
  });

  /// Same key as [RideMap]'s fallback, so a test can assert the schematic map
  /// without knowing which feature drew it.
  static const String fallbackKey = RideMap.fallbackKey;

  final RidePlace from;
  final RidePlace to;
  final ShipmentCarrier? carrier;
  final double height;

  @override
  Widget build(BuildContext context) {
    final ShipmentCarrier? driver = carrier;
    return RideMap(
      from: from,
      to: to,
      height: height,
      vehicleIcon: Icons.local_shipping_rounded,
      captain: driver == null
          ? null
          : RideCaptain(
              id: driver.id,
              name: driver.name,
              photoUrl: driver.photoUrl,
              rating: driver.rating,
              vehicleModel: driver.vehicleModel,
              plate: driver.plate,
              phone: driver.phone,
              lat: driver.lat,
              lng: driver.lng,
            ),
    );
  }
}
