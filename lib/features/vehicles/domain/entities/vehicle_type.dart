import '../../../../core/utils/json_utils.dart';

/// One row of `public.vehicle_types` — the app's only vehicle catalogue.
///
/// The key is the same value in `vehicles.type`, in `shipments.vehicle_type`
/// and in `service_vehicle_types`, which is what lets a board match a request
/// to a vehicle with an equality instead of a list of words. Nothing here is
/// written in code: the admin adds, renames and deactivates a type, and the
/// next read of this row is the change.
class VehicleType {
  const VehicleType({
    required this.key,
    required this.nameAr,
    this.nameEn = '',
    this.icon = '',
    this.descriptionAr = '',
    this.maxWeightKg,
    this.active = true,
    this.sortOrder = 0,
    this.legacyKey = '',
  });

  final String key;
  final String nameAr;
  final String nameEn;
  final String icon;
  final String descriptionAr;
  final int? maxWeightKg;
  final bool active;
  final int sortOrder;

  /// The key this vehicle used to be stored under (`car` for `private`,
  /// `motorcycle` for `scooter`), kept in the database so a row written before
  /// the catalogue existed still resolves while it is being migrated.
  final String legacyKey;

  /// What to print when a key has no row: the key itself, never a guess.
  static VehicleType bare(String key) => VehicleType(key: key, nameAr: key);

  factory VehicleType.fromMap(Map<String, dynamic> map) => VehicleType(
        key: Json.str(map['key']),
        nameAr: Json.str(map['name_ar']),
        nameEn: Json.str(map['name_en']),
        icon: Json.str(map['icon']),
        descriptionAr: Json.str(map['description_ar']),
        maxWeightKg: map['max_weight_kg'] == null ? null : Json.integer(map['max_weight_kg']),
        active: Json.boolean(map['active'], true),
        sortOrder: Json.integer(map['sort_order']),
        legacyKey: Json.str(map['legacy_key']),
      );
}

/// One row of `public.service_vehicle_types`: a vehicle a service offers, with
/// the fare that belongs to that pairing.
///
/// The fare lives here and not on the type, because the same vehicle costs
/// different money in «مندوب توصيل» and in «شحن وطرود». A null fare means the
/// service row's own fare still applies.
class ServiceVehicleType {
  const ServiceVehicleType({
    required this.serviceTypeId,
    required this.vehicleType,
    this.baseFare,
    this.perKm,
    this.minFare,
    this.sortOrder = 0,
    this.active = true,
  });

  final String serviceTypeId;
  final VehicleType vehicleType;
  final double? baseFare;
  final double? perKm;
  final double? minFare;
  final int sortOrder;
  final bool active;

  String get key => vehicleType.key;
  String get label => vehicleType.nameAr;
  String get description => vehicleType.descriptionAr;
  int? get maxWeightKg => vehicleType.maxWeightKg;
}
