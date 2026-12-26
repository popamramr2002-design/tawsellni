import '../../../vehicles/data/vehicle_type_cache.dart';
import '../../../../core/utils/json_utils.dart';

/// Monthly level tier. `commissionDiscount` is subtracted from the company's base rate.
class CaptainLevel {
  const CaptainLevel({
    required this.id,
    required this.name,
    this.minTrips = 0,
    this.maxComplaints = 1000,
    this.commissionDiscount = 0,
    this.sort = 0,
  });

  final String id;
  final String name;
  final int minTrips;
  final int maxComplaints;
  final double commissionDiscount;
  final int sort;

  factory CaptainLevel.fromMap(Map<String, dynamic> map) => CaptainLevel(
        id: Json.str(map['id']),
        name: Json.str(map['name']),
        minTrips: Json.integer(map['min_trips']),
        maxComplaints: Json.integer(map['max_complaints'], 1000),
        commissionDiscount: Json.dbl(map['commission_discount']),
        sort: Json.integer(map['sort']),
      );

  Map<String, dynamic> toMap() => <String, dynamic>{
        'name': name,
        'min_trips': minTrips,
        'max_complaints': maxComplaints,
        'commission_discount': commissionDiscount,
        'sort': sort,
      };

  static const List<CaptainLevel> fallback = <CaptainLevel>[
    CaptainLevel(id: 'starter', name: 'مبتدئ', minTrips: 0, maxComplaints: 1000, sort: 1),
    CaptainLevel(id: 'bronze', name: 'برونزي', minTrips: 15, maxComplaints: 3, commissionDiscount: 3, sort: 2),
    CaptainLevel(id: 'silver', name: 'فضي', minTrips: 40, maxComplaints: 2, commissionDiscount: 5, sort: 3),
    CaptainLevel(id: 'gold', name: 'ذهبي', minTrips: 70, maxComplaints: 1, commissionDiscount: 8, sort: 4),
    CaptainLevel(id: 'diamond', name: 'ماسي', minTrips: 90, maxComplaints: 0, commissionDiscount: 12, sort: 5),
  ];
}

class CaptainProfile {
  const CaptainProfile({
    required this.userId,
    required this.name,
    this.photoUrl,
    this.phone,
    this.rating = 0,
    this.tripsCount = 0,
    this.complaintsCount = 0,
    this.experienceYears = 0,
    this.active = false,
    this.lat,
    this.lng,
    this.docsVerified = false,
    this.blockedUntil,
    this.level,
    this.vehicle,
    this.vehicles = const <VehicleInfo>[],
    this.schoolServiceEnabled = false,
  });

  final String userId;
  final String name;
  final String? photoUrl;
  final String? phone;
  final double rating;
  final int tripsCount;
  final int complaintsCount;
  final int experienceYears;
  final bool active;
  final double? lat;
  final double? lng;
  final bool docsVerified;
  final DateTime? blockedUntil;
  final CaptainLevel? level;

  /// The active vehicle (or the first one when none is active yet).
  final VehicleInfo? vehicle;

  /// Every vehicle the captain registered, active one first.
  final List<VehicleInfo> vehicles;

  /// Captain opted in to the school-transport service.
  final bool schoolServiceEnabled;

  bool get isBlocked => blockedUntil != null && blockedUntil!.isAfter(DateTime.now());
  String get levelName => level?.name ?? 'مبتدئ';

  factory CaptainProfile.fromMap(Map<String, dynamic> map) {
    final Map<String, dynamic> user = Json.map(map['users']);
    final Map<String, dynamic> level = Json.map(map['levels']);
    final List<Map<String, dynamic>> vehicles = Json.maps(map['vehicles']);
    return CaptainProfile(
      userId: Json.str(map['user_id'] ?? user['id']),
      name: Json.str(user['name']),
      photoUrl: Json.strOrNull(user['photo_url']),
      phone: Json.strOrNull(user['phone']),
      rating: Json.dbl(user['rating'], 0),
      tripsCount: Json.integer(map['trips_count']),
      complaintsCount: Json.integer(map['complaints_count']),
      experienceYears: Json.integer(map['experience_years']),
      active: Json.boolean(map['active']),
      lat: map['current_lat'] == null ? null : Json.dbl(map['current_lat']),
      lng: map['current_lng'] == null ? null : Json.dbl(map['current_lng']),
      docsVerified: Json.boolean(map['docs_verified']),
      blockedUntil: Json.dateOrNull(map['blocked_until']),
      level: level.isEmpty ? null : CaptainLevel.fromMap(level),
      vehicles: vehicles.map(VehicleInfo.fromMap).toList(growable: false),
      vehicle: vehicles.isEmpty
          ? null
          : VehicleInfo.fromMap(
              vehicles.firstWhere(
                (Map<String, dynamic> v) => Json.boolean(v['is_active']),
                orElse: () => vehicles.first,
              ),
            ),
      schoolServiceEnabled: Json.boolean(map['school_service_enabled']),
    );
  }

  static const CaptainProfile empty = CaptainProfile(userId: '', name: '');
}

class VehicleInfo {
  const VehicleInfo({
    required this.id,
    this.type = 'private',
    this.brand = '',
    this.model = '',
    this.plate = '',
    this.color = '',
    this.year,
    this.chassis = '',
    this.motor = '',
    this.verified = false,
    this.isActive = false,
    this.rejectReason,
  });

  final String id;
  final String type;
  final String brand;
  final String model;
  final String plate;
  final String color;
  final int? year;
  final String chassis;
  final String motor;
  final bool verified;
  final bool isActive;

  /// Why the admin rejected this vehicle; null when pending or approved.
  final String? rejectReason;

  /// The label comes from `vehicle_types` (see `VehicleTypeCache`), which the
  /// admin owns; a key the catalogue has not loaded prints as itself rather
  /// than as a label this file guessed.
  String get typeLabel => VehicleTypeCache.labelOf(type);
  String get summary => '$brand $model • $plate';

  factory VehicleInfo.fromMap(Map<String, dynamic> map) => VehicleInfo(
        id: Json.str(map['id']),
        type: Json.str(map['type'], 'private'),
        brand: Json.str(map['brand']),
        model: Json.str(map['model']),
        plate: Json.str(map['plate']),
        color: Json.str(map['color']),
        year: map['year'] == null ? null : Json.integer(map['year']),
        chassis: Json.str(map['chassis']),
        motor: Json.str(map['motor']),
        verified: Json.boolean(map['verified']),
        isActive: Json.boolean(map['is_active']),
        rejectReason: Json.strOrNull(map['reject_reason']),
      );
}

class Violation {
  const Violation({required this.id, required this.type, this.note, this.createdAt, this.blockDays = 0});

  final String id;
  final String type;
  final String? note;
  final DateTime? createdAt;
  final int blockDays;

  factory Violation.fromMap(Map<String, dynamic> map) => Violation(
        id: Json.str(map['id']),
        type: Json.str(map['type']),
        note: Json.strOrNull(map['note']),
        createdAt: Json.dateOrNull(map['created_at']),
        blockDays: Json.integer(map['block_days']),
      );
}

/// What the server says about the captain's availability, and the window it
/// measured him against (`my_captain_availability`, 20270300).
///
/// «متاح» is not a switch he presses: it is a position that is arriving now. The
/// state comes from the server so the app cannot show availability the server
/// would not distribute to, and the window comes with it so the app never holds
/// a second copy of the panel's number.
class CaptainAvailabilityState {
  const CaptainAvailabilityState({
    required this.state,
    required this.validitySeconds,
    this.secondsSincePosition,
    this.isOnline = false,
    this.active = false,
  });

  /// off | no_location | stale | available.
  final String state;
  final int validitySeconds;
  final int? secondsSincePosition;
  final bool isOnline;
  final bool active;

  bool get isAvailable => state == 'available';

  /// The position was never sent, or stopped arriving. Both are the same thing
  /// to the person: the app is not telling the server where he is.
  bool get positionMissing => state == 'no_location' || state == 'stale';

  /// Half the window: two beats inside one window, so one lost beat does not
  /// expire him. Never below five seconds. When the server has not answered yet
  /// the interval is short and harmless; the window itself is never invented.
  int get heartbeatSeconds =>
      validitySeconds <= 0 ? 5 : (validitySeconds ~/ 2).clamp(5, 3600);

  factory CaptainAvailabilityState.fromMap(Map<String, dynamic> map) =>
      CaptainAvailabilityState(
        state: Json.str(map['state'], 'off'),
        validitySeconds: Json.integer(map['validity_seconds']),
        secondsSincePosition: map['seconds_since_position'] == null
            ? null
            : Json.integer(map['seconds_since_position']),
        isOnline: Json.boolean(map['is_online']),
        active: Json.boolean(map['active']),
      );

  /// Demo and offline builds: the switch alone, with no window of its own.
  static const CaptainAvailabilityState unknown =
      CaptainAvailabilityState(state: 'off', validitySeconds: 0);
}

/// One row of the captain's own service switches, as the panel defines it.
///
/// The label comes from the panel (`captain_switchable_services.label_ar`), not
/// from the app: which services exist, what they are called and which of them a
/// captain may turn off are the admin's to decide, and the screen only draws
/// what it is given.
class CaptainServiceToggle {
  const CaptainServiceToggle({
    required this.code,
    required this.label,
    required this.enabled,
  });

  final String code;
  final String label;
  final bool enabled;

  factory CaptainServiceToggle.fromMap(Map<String, dynamic> map) =>
      CaptainServiceToggle(
        code: Json.str(map['code']),
        label: Json.str(map['label_ar']),
        enabled: Json.boolean(map['enabled']),
      );
}
