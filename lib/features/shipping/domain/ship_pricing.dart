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
    this.minFare = 0,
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

  /// The same card with the fare the admin saved (`vehicle_details` or the
  /// `service_types` scope row). Only `VehicleFareResolver` calls this; the
  /// literals above are the fallback for a database that has neither.
  ShipVehicle withFare({
    required double baseFare,
    required double perKm,
    double minFare = 0,
  }) =>
      ShipVehicle(
        key: key,
        label: label,
        description: description,
        icon: icon,
        baseFare: baseFare,
        perKm: perKm,
        maxWeightKg: maxWeightKg,
        minFare: minFare,
      );
}

class ShipVehicleCatalog {
  const ShipVehicleCatalog._();

  static const ShipVehicle motorcycle = ShipVehicle(
    key: 'motorcycle',
    label: 'موتوسيكل',
    description: 'طرود صغيرة ومستندات داخل المدينة',
    icon: Icons.two_wheeler_rounded,
    baseFare: 10,
    perKm: 4,
    maxWeightKg: 20,
  );

  static const ShipVehicle car = ShipVehicle(
    key: 'car',
    label: 'سيارة',
    description: 'طرود متوسطة داخل وخارج المدينة',
    icon: Icons.directions_car_rounded,
    baseFare: 20,
    perKm: 6,
    maxWeightKg: 100,
  );

  static const ShipVehicle truck = ShipVehicle(
    key: 'truck',
    label: 'نقل',
    description: 'حمولات ثقيلة وانتقالات',
    icon: Icons.local_shipping_rounded,
    baseFare: 80,
    perKm: 16,
    maxWeightKg: 5000,
  );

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
    'motorcycle': motorcycle,
    'car': car,
    'truck': truck,
    'bike': bike,
    'tuk_tuk': tukTuk,
    'quarter_ton': quarterTon,
    'half_ton': halfTon,
    'dyna': dyna,
    'trailer': trailer,
  };

  /// Vehicles offered for the «مندوب توصيل» (within-city delivery agent) tab.
  static const List<ShipVehicle> deliveryVehicles = <ShipVehicle>[
    motorcycle,
    car,
  ];

  /// Vehicles offered for the «شحن وطرود» (shipping & parcels) tab.
  ///
  /// Fixed set (not tier-dependent): the tier still drives pricing and add-ons,
  /// but the shipping catalogue is the same for every route.
  static const List<ShipVehicle> shippingVehicles = <ShipVehicle>[
    car,
    quarterTon,
    halfTon,
    truck,
  ];

  /// Backwards-compatible alias; ignores the tier on purpose.
  static List<ShipVehicle> shippingForTier(RideTier tier) => shippingVehicles;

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

  /// Maps an admin-managed variant label (Arabic or English) to a catalog
  /// vehicle. Returns `null` when the label does not match any known vehicle.
  static ShipVehicle? fromVariantName(String name) {
    final String n = _normalizeVariantName(name);
    if (n.isEmpty) return null;
    // Prefer an exact vehicle key (admin variants should be keys, not labels).
    final ShipVehicle? exact = byKey(n);
    if (exact != null) return exact;
    // Exact common admin label (labels are not keys).
    final String? aliasKey = _variantAliases[n];
    if (aliasKey != null) {
      final ShipVehicle? aliased = byKey(aliasKey);
      if (aliased != null) return aliased;
    }
    // Fuzzy substring matching, most specific first.
    if (n.contains('تروسيكل') ||
        n.contains('توك') ||
        n.contains('rickshaw') ||
        n.contains('tuk')) {
      return tukTuk;
    }
    if (n.contains('موتو') ||
        n.contains('سكوتر') ||
        n.contains('motorcycle') ||
        n.contains('scooter')) {
      return motorcycle;
    }
    if (n.contains('ربع')) return quarterTon;
    if (n.contains('نص') || n.contains('نصف')) return halfTon;
    if (n.contains('دينا') || n.contains('dyna')) return dyna;
    if (n.contains('تريلا') || n.contains('trailer')) return trailer;
    if (n.contains('شاحنة') ||
        n.contains('truck') ||
        n.contains('نقل')) {
      return truck;
    }
    if (n.contains('مميز') ||
        n.contains('premium') ||
        n.contains('vip')) {
      return car;
    }
    if (n.contains('ملاكي') ||
        n.contains('سيارة') ||
        n.contains('sedan') ||
        n.contains('car')) {
      return car;
    }
    if (n.contains('فان') || n.contains('van')) return car;
    if (n.contains('دراجة') ||
        n.contains('bike') ||
        n.contains('bicycle')) {
      return bike;
    }
    return null;
  }

  static String _normalizeVariantName(String name) {
    String s = name.trim().toLowerCase();
    s = s.replaceAll(RegExp(r'\s+'), ' ');
    s = s.replaceAll(RegExp(r'[\u064B-\u065F\u0670]'), '');
    s = s.replaceAll(RegExp(r'[أإآ]'), 'ا');
    s = s.replaceAll('\u0640', '');
    return s;
  }

  /// Common admin labels (Arabic or English) -> catalog vehicle key.
  static const Map<String, String> _variantAliases = <String, String>{
    'موتوسيكل': 'motorcycle',
    'موتو': 'motorcycle',
    'سكوتر': 'motorcycle',
    'سيارة': 'car',
    'ملاكي': 'car',
    'مميز': 'car',
    'فان': 'car',
    'تروسيكل': 'tuk_tuk',
    'توك توك': 'tuk_tuk',
    'توك': 'tuk_tuk',
    'دراجة': 'bike',
    'ربع نقل': 'quarter_ton',
    'ربع': 'quarter_ton',
    'نص نقل': 'half_ton',
    'نصف نقل': 'half_ton',
    'نص': 'half_ton',
    'نصف': 'half_ton',
    'نقل': 'truck',
    'شاحنة': 'truck',
    'دينا': 'dyna',
    'تريلا': 'trailer',
    'motorcycle': 'motorcycle',
    'scooter': 'motorcycle',
    'car': 'car',
    'sedan': 'car',
    'van': 'car',
    'tuk_tuk': 'tuk_tuk',
    'tuktuk': 'tuk_tuk',
    'tuk tuk': 'tuk_tuk',
    'bike': 'bike',
    'bicycle': 'bike',
    'quarter_ton': 'quarter_ton',
    'quarter': 'quarter_ton',
    'half_ton': 'half_ton',
    'half': 'half_ton',
    'truck': 'truck',
    'dyna': 'dyna',
    'trailer': 'trailer',
  };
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
