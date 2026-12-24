import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/logic/tier_detector.dart';
import 'package:tawsellni/features/rides/domain/entities/ride_models.dart';
import 'package:tawsellni/features/shipping/domain/ship_pricing.dart';
import 'package:tawsellni/features/shipping/providers/shipment_providers.dart';

import 'support/ship_harness.dart';

RidePlace _place(String label, double lat, double lng) => RidePlace(
      label: label,
      lat: lat,
      lng: lng,
      governorateId: 'g-cairo',
      neighborhoodId: 'n-maadi',
    );

double _legKm(RidePlace a, RidePlace b) =>
    distanceKm(a.asLocation, b.asLocation);

void main() {
  final RidePlace helwan = _place('حلوان', 29.8414, 31.3342);
  final RidePlace nasr = _place('مدينة نصر', 30.0511, 31.3437);

  test('no route keeps the distance at zero even with stops', () {
    final ProviderContainer container = shipContainer();
    container.read(shipBookingProvider.notifier).addStop(helwan);

    expect(container.read(shipDistanceProvider), 0);
  });

  test('distance sums every leg through the stops in order', () {
    final ProviderContainer container = shipContainer();
    final ShipmentBookingController controller =
        container.read(shipBookingProvider.notifier);
    final RidePlace from = maadi();
    final RidePlace to = maadiStreet();
    controller.setFrom(from);
    controller.setTo(to);

    final double direct = _legKm(from, to);
    expect(container.read(shipDistanceProvider), closeTo(direct, 1e-9));

    controller.addStop(helwan);
    final double oneStop = _legKm(from, helwan) + _legKm(helwan, to);
    expect(container.read(shipDistanceProvider), closeTo(oneStop, 1e-9));
    expect(oneStop, greaterThan(direct));

    controller.addStop(nasr);
    final double twoStops = _legKm(from, helwan) +
        _legKm(helwan, nasr) +
        _legKm(nasr, to);
    expect(container.read(shipDistanceProvider), closeTo(twoStops, 1e-9));

    controller.removeStop(1);
    expect(container.read(shipDistanceProvider), closeTo(oneStop, 1e-9));

    final RidePlace replaced = _place('المقطم', 30.0131, 31.3025);
    controller.setStop(0, replaced);
    expect(
      container.read(shipDistanceProvider),
      closeTo(_legKm(from, replaced) + _legKm(replaced, to), 1e-9),
    );
  });

  test('the fare quote uses the multi-stop distance but keeps the from/to tier',
      () {
    final ProviderContainer container = shipContainer();
    final ShipmentBookingController controller =
        container.read(shipBookingProvider.notifier);
    controller.setFrom(maadi());
    controller.setTo(maadiStreet());
    chooseShipVehicle(container);
    final ShipQuote direct = container.read(shipQuoteProvider)!;

    // A stop in another governorate adds distance but must not change the tier
    // of the route, which is decided by the pickup and dropoff only.
    final RidePlace gizaStop = _place('الدقي', 30.0382, 31.2118);
    controller.addStop(gizaStop);
    final RideTier? tier = container.read(shipTierProvider);
    final ShipQuote withStop = container.read(shipQuoteProvider)!;

    expect(tier, RideTier.intra);
    expect(container.read(shipDistanceProvider),
        closeTo(_legKm(maadi(), gizaStop) + _legKm(gizaStop, maadiStreet()), 1e-9));
    expect(withStop.distanceKm,
        closeTo(container.read(shipDistanceProvider), 1e-9));
    expect(withStop.total, greaterThan(direct.total));

    // Removing the stop brings the original fare back.
    controller.removeStop(0);
    expect(container.read(shipQuoteProvider)!.total, direct.total);
  });
}
