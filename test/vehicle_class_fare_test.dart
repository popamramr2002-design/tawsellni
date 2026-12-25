import 'package:flutter_test/flutter_test.dart';

import 'package:tawsellni/core/logic/tier_detector.dart';
import 'package:tawsellni/features/rider_orders/data/service_fares.dart';
import 'package:tawsellni/features/rides/domain/ride_vehicles.dart';
import 'package:tawsellni/features/vehicles/domain/entities/vehicle_type.dart';

/// The admin can price a class inside a service, and that price has to win.
///
/// Before this, the class row was read and then outranked by the zone, so a فان
/// and a موتوسيكل quoted the same money and the per-class columns were
/// decorative. These two tests are the difference: one class row with a fare
/// changes the answer, and one without a fare changes nothing.
void main() {
  ServiceVehicleType offer({double? base, double? perKm}) => ServiceVehicleType(
        serviceTypeId: 'svc-1',
        vehicleType: const VehicleType(key: 'van', nameAr: 'فان'),
        baseFare: base,
        perKm: perKm,
      );

  // The resolver does not care which class it is, only that a class row can
  // outrank the zone. The card is built from a panel row, as the screen does.
  RideVehicle car() => RideVehicle.fromOffer(
        offer(),
        icon: vehicleIcon('van'),
        baseFare: 0,
        perKm: 0,
      );

  test('a class fare from the panel beats the zone fare', () {
    final FareLine fare = VehicleFareResolver.forRide(
      car(),
      scopeCode: 'inside_city',
      classFare: offer(base: 180, perKm: 12),
    );
    expect(fare.baseFare, 180);
    expect(fare.perKm, 12);
  });

  test('a class row with no fare changes nothing', () {
    final FareLine withoutRow = VehicleFareResolver.forRide(car(), scopeCode: 'inside_city');
    final FareLine withEmptyRow = VehicleFareResolver.forRide(
      car(),
      scopeCode: 'inside_city',
      classFare: offer(),
    );
    expect(withEmptyRow.baseFare, withoutRow.baseFare);
    expect(withEmptyRow.perKm, withoutRow.perKm);
  });
}
