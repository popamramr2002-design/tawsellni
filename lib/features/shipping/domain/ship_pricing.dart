import 'package:material_ui/material_ui.dart';

import '../../../core/logic/tier_detector.dart';
import '../../rider_orders/data/service_fares.dart';
import '../../vehicles/domain/entities/vehicle_type.dart';
import 'entities/shipment_models.dart';

/// One freight vehicle card of the booking form.
///
/// One card is one `service_vehicle_types` row: the key, the label, the icon
/// and the fare all come from the database, and the admin decides which
/// vehicles a service offers. Nothing about a vehicle is written here.
@immutable
class ShipVehicle {
  const ShipVehicle({
    required this.key,
    required this.label,
    required this.description,
    required this.icon,
    this.baseFare = 15,
    this.perKm = 5,
    this.maxWeightKg = 20,
    this.minFare = 0,
    this.priced = true,
  });

  /// `shipments.vehicle_type` value (`bike`, `tuk_tuk`, `quarter_ton`, …).
  final String key;
  final String label;
  final String description;
  final IconData icon;
  final double baseFare;
  final double perKm;
  final int maxWeightKg;

  /// The least the rider pays for this vehicle, from the `service_types` scope
  /// row the admin priced. Read and carried, not applied yet: a floor raises the
  /// price of very short trips, which is the operator's decision.
  final double minFare;

  /// Whether the admin put a fare on this vehicle in this service. A card with
  /// no fare is shown and choosable, and never quoted: the form says «السعر غير
  /// متاح» instead of turning a missing number into a free delivery.
  final bool priced;

  /// The card for one `service_vehicle_types` row.
  ///
  /// [scopeFare] is the service's own row in `service_types`, and it answers
  /// only where the class row is empty. The rule is the one
  /// `VehicleFareResolver` already states for rides: the class row outranks the
  /// service, and a class row with no fare set is not an answer — it falls
  /// through rather than making the service unbookable.
  ///
  /// This is what killed «شحن وطرود»: all five freight rows had base_fare,
  /// per_km and min_fare null while `service_types.freight` carried 40 + 11/km
  /// with a 150 floor, and the screen read only the class row, so every card
  /// said «السعر غير متاح» and «اطلب الشحن» never enabled.
  factory ShipVehicle.fromServiceVehicle(
    ServiceVehicleType offer, {
    ServiceFare? scopeFare,
  }) {
    final double? baseFare = offer.baseFare ?? scopeFare?.baseFare;
    final double? perKm = offer.perKm ?? scopeFare?.perKm;
    return ShipVehicle(
      key: offer.key,
      label: offer.label,
      description: offer.description,
      icon: shipVehicleIcon(offer.vehicleType.icon),
      baseFare: baseFare ?? 0,
      perKm: perKm ?? 0,
      maxWeightKg: offer.maxWeightKg ?? 0,
      minFare: offer.minFare ?? scopeFare?.minFare ?? 0,
      priced: baseFare != null && perKm != null,
    );
  }
}

/// The icon the catalogue row names, or a lorry when the name is one this app
/// does not draw. Icons are the one part of a vehicle that cannot come from a
/// database column: a row holds a name, the app holds the drawing.
IconData shipVehicleIcon(String name) => switch (name) {
      'directions_car_rounded' => Icons.directions_car_rounded,
      'two_wheeler_rounded' => Icons.two_wheeler_rounded,
      'pedal_bike_rounded' => Icons.pedal_bike_rounded,
      'electric_rickshaw_rounded' => Icons.electric_rickshaw_rounded,
      'airport_shuttle_rounded' => Icons.airport_shuttle_rounded,
      'fire_truck_rounded' => Icons.fire_truck_rounded,
      'directions_bus_rounded' => Icons.directions_bus_rounded,
      _ => Icons.local_shipping_rounded,
    };

/// A freight price broken into the lines the price card shows.
@immutable
class ShipQuote {
  const ShipQuote({
    required this.sizeFee,
    required this.distanceFee,
    required this.addOnsFee,
    required this.codFee,
    required this.tierMultiplier,
    required this.serviceFee,
    required this.total,
    required this.distanceKm,
    this.minimumTopUp = 0,
    this.addOnKeys = const <String>[],
  });

  /// What the service's `min_fare` added to a fare that came out under it.
  ///
  /// Zero for most parcels. It is its own line rather than being folded into
  /// the distance, because a receipt whose lines do not add up to the total is
  /// worse than one extra row.
  final double minimumTopUp;

  final double sizeFee;
  final double distanceFee;

  /// Flat add-ons (تأمين، تبريد، …).
  final double addOnsFee;

  /// The 1% collection fee of «الدفع عند الاستلام».
  final double codFee;
  final double tierMultiplier;
  final double serviceFee;
  final double total;
  final double distanceKm;
  final List<String> addOnKeys;

  /// Vehicle fare plus the package surcharge, before the tier multiplier.
  double get base => sizeFee + distanceFee;

  bool get hasAddOns => addOnsFee > 0;
}

/// Freight fare rules.
///
/// `base = vehicle.baseFare + vehicle.perKm × km + size.surcharge`, then the
/// Step 5 tier multiplier, then the add-ons, then the platform fee. The total is
/// rounded **up** to the pound so the CTA and the receipt always agree.
class ShipPricingCalculator {
  const ShipPricingCalculator({this.serviceFee = 5, this.maxKm = 500});

  final double serviceFee;

  /// Guard against a bad geocode sending the fare to the moon.
  final double maxKm;

  ShipQuote quote({
    required ShipVehicle vehicle,
    required ShipmentSize size,
    required double distanceKm,
    required RideTier tier,
    Set<String> addOnKeys = const <String>{},
  }) {
    final double km = distanceKm.isFinite && distanceKm > 0
        ? (distanceKm > maxKm ? maxKm.toDouble() : distanceKm)
        : 0;
    final double distanceFee = vehicle.baseFare + vehicle.perKm * km;
    final double multiplier = getMultiplier(tier);
    final double subtotal = (distanceFee + size.surcharge) * multiplier;
    // The floor the admin set on the service. A `min_fare` the panel writes and
    // the quote ignores is a value he set that the app does not obey, and this
    // one is money. It applies to the fare, before add-ons and the service fee,
    // so an add-on still costs what it costs.
    final double floorGap = vehicle.minFare > 0 && subtotal < vehicle.minFare
        ? vehicle.minFare - subtotal
        : 0;

    double addOns = 0;
    double percent = 0;
    for (final String key in addOnKeys) {
      final ShipmentAddOn? addOn = ShipmentAddOnCatalog.byKey(key);
      if (addOn == null || !addOn.availableFor(tier)) continue;
      addOns += addOn.fixedFee;
      percent += addOn.percentFee;
    }
    final double cod = subtotal * percent;
    final double total = subtotal + floorGap + addOns + cod + serviceFee;

    return ShipQuote(
      sizeFee: _round(size.surcharge),
      distanceFee: _round(distanceFee),
      addOnsFee: _round(addOns),
      codFee: _round(cod),
      tierMultiplier: multiplier,
      serviceFee: _round(serviceFee),
      minimumTopUp: _round(floorGap),
      total: total.ceilToDouble(),
      distanceKm: km,
      addOnKeys: <String>[for (final String key in addOnKeys) if (ShipmentAddOnCatalog.byKey(key) != null) key],
    );
  }

  /// Convenience overload used by the providers and the tests.
  ShipQuote forShipment({
    required ShipVehicle vehicle,
    required ShipmentSize size,
    required double distanceKm,
    required RideTier tier,
    Set<String> addOnKeys = const <String>{},
  }) =>
      quote(
        vehicle: vehicle,
        size: size,
        distanceKm: distanceKm,
        tier: tier,
        addOnKeys: addOnKeys,
      );

  double _round(double value) => (value * 100).roundToDouble() / 100;
}
