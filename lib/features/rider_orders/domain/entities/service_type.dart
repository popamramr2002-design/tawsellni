import 'package:material_ui/material_ui.dart';

import '../../../../core/utils/json_utils.dart';

enum ServiceScope { insideCity, intercity, freight, parcel, market, scooter, premium, sedan, pickup }

class ServiceType {
  const ServiceType({
    required this.id,
    required this.code,
    required this.name,
    required this.icon,
    required this.baseFare,
    required this.perKm,
    required this.perMin,
    required this.minFare,
    this.hourlyRate = 0,
    this.scope = ServiceScope.insideCity,
    this.variants = const <String>[],
    this.sortOrder = 0,
  });

  final String id;
  final String code;
  final String name;
  final String icon;
  final double baseFare;
  final double perKm;
  final double perMin;
  final double minFare;

  /// Fare per started hour, used when the trip has more than one destination
  /// («أكثر من وجهة») instead of the per-kilometre fare. The admin can override
  /// it per vehicle in the dashboard (`vehicle_options` setting).
  final double hourlyRate;
  final ServiceScope scope;
  final List<String> variants;
  final int sortOrder;

  factory ServiceType.fromMap(Map<String, dynamic> map) => ServiceType(
        id: Json.str(map['id']),
        code: Json.str(map['code']),
        name: Json.str(map['name']),
        icon: Json.str(map['icon'], 'directions_car'),
        baseFare: Json.dbl(map['base_fare']),
        perKm: Json.dbl(map['per_km']),
        perMin: Json.dbl(map['per_min']),
        minFare: Json.dbl(map['min_fare']),
        hourlyRate: Json.dbl(map['hourly_rate']),
        scope: _scopeFrom(map['scope']),
        variants: Json.strings(map['variants']),
        sortOrder: Json.integer(map['sort_order']),
      );

  static ServiceScope _scopeFrom(Object? raw) {
    return switch (raw?.toString()) {
      'intercity' => ServiceScope.intercity,
      'freight' => ServiceScope.freight,
      'parcel' => ServiceScope.parcel,
      'market' => ServiceScope.market,
      'scooter' => ServiceScope.scooter,
      'premium' => ServiceScope.premium,
      'sedan' => ServiceScope.sedan,
      'pickup' => ServiceScope.pickup,
      _ => ServiceScope.insideCity,
    };
  }

  IconData get iconData => switch (code) {
        'intercity' => Icons.map_rounded,
        'freight' => Icons.local_shipping_rounded,
        'parcel' => Icons.inventory_2_rounded,
        'market' => Icons.shopping_basket_rounded,
        'scooter' => Icons.two_wheeler_rounded,
        'premium' => Icons.workspace_premium_rounded,
        'sedan' => Icons.directions_car_filled_rounded,
        'pickup' => Icons.local_shipping_rounded,
        _ => Icons.location_city_rounded,
      };

  static const List<ServiceType> fallback = <ServiceType>[
    ServiceType(
      id: 'inside_city',
      code: 'inside_city',
      name: 'داخل المدينة',
      icon: 'location_city',
      baseFare: 12,
      perKm: 6.5,
      perMin: 1,
      minFare: 25,
      hourlyRate: 90,
      variants: <String>['موتوسيكل', 'ملاكي', 'مميز', 'فان', 'طرود'],
      sortOrder: 1,
    ),
    ServiceType(
      id: 'intercity',
      code: 'intercity',
      name: 'خارج المدينة',
      icon: 'map',
      baseFare: 30,
      perKm: 9,
      perMin: 1.2,
      minFare: 90,
      scope: ServiceScope.intercity,
      hourlyRate: 140,
      variants: <String>['موتوسيكل', 'ملاكي', 'مميز', 'فان', 'طرود'],
      sortOrder: 2,
    ),
    ServiceType(
      id: 'freight',
      code: 'freight',
      name: 'الشحن والنقل',
      icon: 'local_shipping',
      baseFare: 40,
      perKm: 11,
      perMin: 1.2,
      minFare: 150,
      scope: ServiceScope.freight,
      hourlyRate: 180,
      variants: <String>['تروسيكل', 'ربع نقل', 'نص نقل', 'نقل', 'فان'],
      sortOrder: 3,
    ),
    ServiceType(
      id: 'parcel',
      code: 'parcel',
      name: 'الطرود',
      icon: 'inventory_2',
      baseFare: 15,
      perKm: 7,
      perMin: 0.8,
      minFare: 30,
      scope: ServiceScope.parcel,
      sortOrder: 9,
    ),
    ServiceType(
      id: 'market',
      code: 'market',
      name: 'طازة',
      icon: 'shopping_basket',
      baseFare: 15,
      perKm: 6.5,
      perMin: 0.8,
      minFare: 25,
      scope: ServiceScope.market,
      sortOrder: 4,
    ),
    ServiceType(
      id: 'scooter',
      code: 'scooter',
      name: 'سكوتر',
      icon: 'two_wheeler',
      baseFare: 10,
      perKm: 4.5,
      perMin: 0.6,
      minFare: 18,
      scope: ServiceScope.scooter,
      sortOrder: 6,
    ),
    ServiceType(
      id: 'premium',
      code: 'premium',
      name: 'مميز',
      icon: 'workspace_premium',
      baseFare: 25,
      perKm: 9.5,
      perMin: 1.5,
      minFare: 45,
      scope: ServiceScope.premium,
      sortOrder: 8,
    ),
    ServiceType(
      id: 'sedan',
      code: 'sedan',
      name: 'ملاكي',
      icon: 'directions_car',
      baseFare: 15,
      perKm: 7,
      perMin: 1,
      minFare: 30,
      scope: ServiceScope.sedan,
      sortOrder: 5,
    ),
    ServiceType(
      id: 'pickup',
      code: 'pickup',
      name: 'بيك اب',
      icon: 'pickup',
      baseFare: 22,
      perKm: 8,
      perMin: 1.1,
      minFare: 40,
      scope: ServiceScope.pickup,
      variants: <String>['ربع نقل', 'نص نقل'],
      sortOrder: 7,
    ),
  ];
}
