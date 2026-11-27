import 'package:material_ui/material_ui.dart';

import '../../../core/logic/tier_detector.dart';
import 'entities/shipment_models.dart';

/// One freight vehicle card of the booking form.
///
/// These are *freight* vehicles, not the ride catalogue: a parcel moves on a
/// bike or a half-ton pickup, never on a private car. The three tiers still
/// decide which ones are offered — see [ShipVehicleCatalog.forTier].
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
  });

  /// `shipments.vehicle_type` value (`bike`, `tuk_tuk`, `quarter_ton`, …).
  final String key;
  final String label;
  final String description;
  final IconData icon;
  final double baseFare;
  final double perKm;
  final int maxWeightKg;
}

class ShipVehicleCatalog {
  const ShipVehicleCatalog._();

  static const ShipVehicle bike = ShipVehicle(
    key: 'bike',
    label: 'دراجة',
    description: 'مستندات وأكياس صغيرة داخل الحي',
    icon: Icons.pedal_bike_rounded,
    baseFare: 12,
    perKm: 3.5,
    maxWeightKg: 5,
  );

  static const ShipVehicle tukTuk = ShipVehicle(
    key: 'tuk_tuk',
    label: 'توك توك',
    description: 'طرود خفيفة داخل الأحياء الضيقة',
    icon: Icons.electric_rickshaw_rounded,
    baseFare: 16,
    perKm: 4.5,
    maxWeightKg: 15,
  );

  static const ShipVehicle quarterTon = ShipVehicle(
    key: 'quarter_ton',
    label: 'ربع نقل',
    description: 'حتى ربع طن — أكياس وأجهزة',
    icon: Icons.local_shipping_rounded,
    baseFare: 30,
    perKm: 8,
    maxWeightKg: 250,
  );

  static const ShipVehicle halfTon = ShipVehicle(
    key: 'half_ton',
    label: 'نصف نقل',
    description: 'حتى نصف طن — أثاث وأجهزة كبيرة',
    icon: Icons.local_shipping_rounded,
    baseFare: 45,
    perKm: 11,
    maxWeightKg: 500,
  );

  static const ShipVehicle dyna = ShipVehicle(
    key: 'dyna',
    label: 'دينا',
    description: 'بضائع بين المحافظات حتى 3 طن',
    icon: Icons.fire_truck_rounded,
    baseFare: 70,
    perKm: 15,
    maxWeightKg: 3000,
  );

  static const ShipVehicle trailer = ShipVehicle(
    key: 'trailer',
    label: 'تريلا',
    description: 'حمولات ثقيلة بين المحافظات',
    icon: Icons.fire_truck_rounded,
    baseFare: 120,
    perKm: 22,
    maxWeightKg: 20000,
  );

  /// The keys each tier offers, in display order: 4 / 4 / 3.
  ///
  /// The ride catalogue (`getVehicleFilter`) splits the same three tiers into
  /// riding vehicles; freight needs its own list, but the same tier decides how
  /// far the shipment may go.
  static List<String> filterFor(RideTier tier) => switch (tier) {
        RideTier.intra => const <String>['bike', 'tuk_tuk', 'quarter_ton', 'half_ton'],
        RideTier.inter => const <String>['quarter_ton', 'half_ton', 'dyna', 'trailer'],
        RideTier.travel => const <String>['half_ton', 'dyna', 'trailer'],
      };

  static const Map<String, ShipVehicle> _all = <String, ShipVehicle>{
    'bike': bike,
    'tuk_tuk': tukTuk,
    'quarter_ton': quarterTon,
    'half_ton': halfTon,
    'dyna': dyna,
    'trailer': trailer,
  };

  static List<ShipVehicle> forTier(RideTier tier) => <ShipVehicle>[
        for (final String key in filterFor(tier))
          _all[key] ?? ShipVehicle(
            key: key,
            label: key,
            description: 'مركبة شحن معتمدة',
            icon: Icons.local_shipping_rounded,
          ),
      ];

  static ShipVehicle? byKey(String key) => _all[key];
}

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
    this.addOnKeys = const <String>[],
  });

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

    double addOns = 0;
    double percent = 0;
    for (final String key in addOnKeys) {
      final ShipmentAddOn? addOn = ShipmentAddOnCatalog.byKey(key);
      if (addOn == null || !addOn.availableFor(tier)) continue;
      addOns += addOn.fixedFee;
      percent += addOn.percentFee;
    }
    final double cod = subtotal * percent;
    final double total = subtotal + addOns + cod + serviceFee;

    return ShipQuote(
      sizeFee: _round(size.surcharge),
      distanceFee: _round(distanceFee),
      addOnsFee: _round(addOns),
      codFee: _round(cod),
      tierMultiplier: multiplier,
      serviceFee: _round(serviceFee),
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
