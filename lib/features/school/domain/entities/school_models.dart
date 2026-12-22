import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../../core/utils/json_utils.dart';

/// Vehicles allowed on a school line: a van shares the ride with classmates, a
/// private car keeps the seat to the child (or two siblings).
enum SchoolVehicle { van, sedan }

extension SchoolVehicleX on SchoolVehicle {
  String get key => this == SchoolVehicle.van ? 'van' : 'sedan';

  String get label => this == SchoolVehicle.van ? 'فان مدرسي' : 'سيارة ملاكي';

  String get description => this == SchoolVehicle.van
      ? 'فان 12 مقعدًا مع مشرف — الأوفر لكل الاشتراكات'
      : 'ملاكي 4 مقاعد — خصوصية أكبر ووقت أقصر للطالب';

  int get seats => this == SchoolVehicle.van ? 12 : 4;

  /// The private car costs more because the seat is not shared.
  double get priceFactor => this == SchoolVehicle.van ? 1 : 1.3;

  IconData get icon =>
      this == SchoolVehicle.van ? Icons.airport_shuttle_rounded : Icons.directions_car_filled_rounded;

  static SchoolVehicle fromKey(String? value) =>
      value == 'sedan' ? SchoolVehicle.sedan : SchoolVehicle.van;
}

/// Egyptian school week: السبت → الخميس. Values are [DateTime.weekday]
/// (1 = Monday … 7 = Sunday) so they compare with real dates.
const List<int> schoolWeekdays = <int>[6, 7, 1, 2, 3, 4];

String schoolWeekdayLabel(int weekday) => switch (weekday) {
      6 => 'السبت',
      7 => 'الأحد',
      1 => 'الاثنين',
      2 => 'الثلاثاء',
      3 => 'الأربعاء',
      4 => 'الخميس',
      5 => 'الجمعة',
      _ => 'يوم',
    };

/// Straight-line distance in kilometres between two points (haversine).
double schoolDistanceKm({
  required double fromLat,
  required double fromLng,
  required double toLat,
  required double toLng,
}) {
  const double earthKm = 6371;
  final double dLat = (toLat - fromLat) * math.pi / 180;
  final double dLng = (toLng - fromLng) * math.pi / 180;
  final double lat1 = fromLat * math.pi / 180;
  final double lat2 = toLat * math.pi / 180;
  final double a = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(lat1) * math.cos(lat2) * math.sin(dLng / 2) * math.sin(dLng / 2);
  return 2 * earthKm * math.atan2(math.sqrt(a), math.sqrt(1 - a));
}

/// A school the platform serves. Pickup and drop-off points are the school gate.
class School {
  const School({
    required this.id,
    required this.name,
    required this.area,
    required this.address,
    required this.lat,
    required this.lng,
    this.stages = const <String>[],
    this.active = true,
    this.monthlyPrice = 0,
    this.quarterlyPrice = 0,
    this.annualPrice = 0,
    this.siblingDiscountSecond = 10,
    this.siblingDiscountThird = 15,
    this.registrationFee = 0,
  });

  final String id;
  final String name;
  final String area;
  final String address;
  final double lat;
  final double lng;

  /// Grades the school covers, e.g. «ابتدائي» أو «إعدادي».
  final List<String> stages;
  final bool active;

  /// The monthly seat price the admin panel sets for this school
  /// (`schools.monthly_price`). Zero means the school has no catalogue price
  /// yet, and the seat is quoted from the distance formula instead.
  final double monthlyPrice;
  final double quarterlyPrice;
  final double annualPrice;

  /// Percent off for the second and third child of the same family
  /// (`schools.sibling_discount_second` / `_third`).
  final double siblingDiscountSecond;
  final double siblingDiscountThird;

  final double registrationFee;

  bool get hasCataloguePrice => monthlyPrice > 0;

  factory School.fromMap(Map<String, dynamic> map) => School(
        id: Json.str(map['id']),
        name: Json.str(map['name']),
        area: Json.str(map['area']),
        address: Json.str(map['address'], Json.str(map['name'])),
        lat: Json.dbl(map['lat']),
        lng: Json.dbl(map['lng']),
        stages: Json.strings(map['stages']),
        active: Json.boolean(map['active'], true),
        monthlyPrice: Json.dbl(map['monthly_price']),
        quarterlyPrice: Json.dbl(map['quarterly_price']),
        annualPrice: Json.dbl(map['annual_price']),
        siblingDiscountSecond:
            Json.dbl(map['sibling_discount_second'], fallbackSiblingDiscount),
        siblingDiscountThird:
            Json.dbl(map['sibling_discount_third'], fallbackSiblingDiscount),
        registrationFee: Json.dbl(map['registration_fee']),
      );

  /// The percent the migration seeds for `sibling_discount_second`, used only
  /// when a school row has no value of its own.
  static const double fallbackSiblingDiscount = 10;

  Map<String, dynamic> toInsert() => <String, dynamic>{
        'name': name,
        'area': area,
        'address': address,
        'lat': lat,
        'lng': lng,
        'stages': stages,
        'active': active,
      };
}

enum SchoolSubscriptionStatus { pending, active, paused, cancelled }

extension SchoolSubscriptionStatusX on SchoolSubscriptionStatus {
  String get label => switch (this) {
        SchoolSubscriptionStatus.pending => 'بانتظار الاعتماد',
        SchoolSubscriptionStatus.active => 'نشط',
        SchoolSubscriptionStatus.paused => 'موقوف مؤقتًا',
        SchoolSubscriptionStatus.cancelled => 'ملغي',
      };

  String get apiValue => switch (this) {
        SchoolSubscriptionStatus.pending => 'pending',
        SchoolSubscriptionStatus.active => 'active',
        SchoolSubscriptionStatus.paused => 'paused',
        SchoolSubscriptionStatus.cancelled => 'cancelled',
      };

  static SchoolSubscriptionStatus fromName(String? name) => switch (name) {
        'active' => SchoolSubscriptionStatus.active,
        'paused' => SchoolSubscriptionStatus.paused,
        'cancelled' => SchoolSubscriptionStatus.cancelled,
        _ => SchoolSubscriptionStatus.pending,
      };
}

/// A monthly school seat: one child, one school, a fixed weekly schedule and a
/// captain who runs the line.
class SchoolSubscription {
  const SchoolSubscription({
    required this.id,
    required this.guardianId,
    required this.guardianName,
    required this.guardianPhone,
    required this.childName,
    required this.childGrade,
    required this.schoolId,
    required this.schoolName,
    required this.schoolArea,
    required this.pickupAddress,
    required this.pickupLat,
    required this.pickupLng,
    required this.distanceKm,
    required this.vehicle,
    required this.days,
    required this.morningTime,
    this.returnTime,
    required this.roundTrip,
    required this.monthlyPrice,
    required this.startsOn,
    required this.createdAt,
    this.status = SchoolSubscriptionStatus.pending,
    this.captainId,
    this.captainName,
    this.captainPhone,
    this.matronName,
    this.matronPhone,
    this.notes,
    this.paymentMethod = 'cash',
  });

  final String id;
  final String guardianId;
  final String guardianName;
  final String guardianPhone;
  final String childName;
  final String childGrade;
  final String schoolId;
  final String schoolName;
  final String schoolArea;
  final String pickupAddress;
  final double pickupLat;
  final double pickupLng;
  final double distanceKm;
  final SchoolVehicle vehicle;

  /// [DateTime.weekday] values (السبت … الخميس).
  final List<int> days;

  /// 24-hour «HH:mm» — kept as text so the same value is shown, stored and
  /// sent to the captain without timezone drift.
  final String morningTime;
  final String? returnTime;
  final bool roundTrip;
  final double monthlyPrice;
  final DateTime startsOn;
  final DateTime createdAt;
  final SchoolSubscriptionStatus status;
  final String? captainId;
  final String? captainName;
  final String? captainPhone;

  /// The line's matron — the adult the guardian calls about a child on board.
  final String? matronName;
  final String? matronPhone;
  final String? notes;

  /// 'cash' (monthly to the captain) or 'wallet' (debited from the balance).
  final String paymentMethod;

  bool get isLive =>
      status == SchoolSubscriptionStatus.active || status == SchoolSubscriptionStatus.pending;
  bool get hasCaptain => (captainName ?? '').isNotEmpty;

  /// What the captain is paid after the 10% platform commission.
  /// What the captain keeps after the platform commission.
  ///
  /// [commissionPercent] is the admin's `commission_rides` (the same row
  /// `company_commission_rate()` charges), so the captain's line and the payout
  /// cannot disagree. It used to be a fixed 10% here.
  double captainNet(double commissionPercent) {
    final double rate = commissionPercent.clamp(0, 100);
    return (monthlyPrice * (1 - rate / 100) * 100).roundToDouble() / 100;
  }

  String get scheduleLabel => days.map(schoolWeekdayLabel).join(' • ');

  SchoolSubscription copyWith({
    SchoolSubscriptionStatus? status,
    String? captainId,
    String? captainName,
  }) =>
      SchoolSubscription(
        id: id,
        guardianId: guardianId,
        guardianName: guardianName,
        guardianPhone: guardianPhone,
        childName: childName,
        childGrade: childGrade,
        schoolId: schoolId,
        schoolName: schoolName,
        schoolArea: schoolArea,
        pickupAddress: pickupAddress,
        pickupLat: pickupLat,
        pickupLng: pickupLng,
        distanceKm: distanceKm,
        vehicle: vehicle,
        days: days,
        morningTime: morningTime,
        returnTime: returnTime,
        roundTrip: roundTrip,
        monthlyPrice: monthlyPrice,
        startsOn: startsOn,
        createdAt: createdAt,
        status: status ?? this.status,
        captainId: captainId ?? this.captainId,
        captainName: captainName ?? this.captainName,
        captainPhone: captainPhone,
        matronName: matronName,
        matronPhone: matronPhone,
        notes: notes,
        paymentMethod: paymentMethod,
      );

  factory SchoolSubscription.fromMap(Map<String, dynamic> map) {
    final List<int> days = (map['days'] as List<dynamic>? ?? const <dynamic>[])
        .map((dynamic value) => Json.integer(value))
        .where((int value) => value >= 1 && value <= 7)
        .toList();
    return SchoolSubscription(
      id: Json.str(map['id']),
      guardianId: Json.str(map['guardian_id']),
      guardianName: Json.str(map['guardian_name'], 'ولي الأمر'),
      guardianPhone: Json.str(map['guardian_phone']),
      childName: Json.str(map['child_name']),
      childGrade: Json.str(map['child_grade']),
      schoolId: Json.str(map['school_id']),
      schoolName: Json.str(map['school_name']),
      schoolArea: Json.str(map['school_area']),
      pickupAddress: Json.str(map['pickup_address']),
      pickupLat: Json.dbl(map['pickup_lat']),
      pickupLng: Json.dbl(map['pickup_lng']),
      distanceKm: Json.dbl(map['distance_km']),
      vehicle: SchoolVehicleX.fromKey(Json.strOrNull(map['vehicle'])),
      days: days.isEmpty ? schoolWeekdays : days,
      morningTime: Json.str(map['morning_time'], '06:45'),
      returnTime: Json.strOrNull(map['return_time']),
      roundTrip: Json.boolean(map['round_trip'], true),
      monthlyPrice: Json.dbl(map['monthly_price']),
      startsOn: Json.date(map['starts_on']),
      createdAt: Json.date(map['created_at']),
      status: SchoolSubscriptionStatusX.fromName(Json.strOrNull(map['status'])),
      captainId: Json.strOrNull(map['captain_id']),
      captainName: Json.strOrNull(map['captain_name']),
      captainPhone: Json.strOrNull(map['captain_phone']),
      matronName: Json.strOrNull(map['matron_name']),
      matronPhone: Json.strOrNull(map['matron_phone']),
      notes: Json.strOrNull(map['notes']),
      paymentMethod: Json.str(map['payment_method'], 'cash'),
    );
  }

  Map<String, dynamic> toInsert() => <String, dynamic>{
        'guardian_id': guardianId,
        'guardian_name': guardianName,
        'guardian_phone': guardianPhone,
        'child_name': childName,
        'child_grade': childGrade,
        'school_id': schoolId,
        'school_name': schoolName,
        'school_area': schoolArea,
        'pickup_address': pickupAddress,
        'pickup_lat': pickupLat,
        'pickup_lng': pickupLng,
        'distance_km': distanceKm,
        'vehicle': vehicle.key,
        'days': days,
        'morning_time': morningTime,
        'return_time': returnTime,
        'round_trip': roundTrip,
        'monthly_price': monthlyPrice,
        'starts_on': startsOn.toUtc().toIso8601String(),
        'status': status.apiValue,
        'notes': notes,
        'payment_method': paymentMethod,
      };
}

/// Price breakdown of one school seat, so the parent sees exactly what the
/// monthly figure is made of.
class SchoolQuote {
  const SchoolQuote({
    required this.distanceKm,
    required this.vehicle,
    required this.daysPerWeek,
    required this.roundTrip,
    required this.perDay,
    required this.monthly,
    required this.minimumApplied,
    this.siblingDiscountPercent = 10,
  });

  final double distanceKm;
  final SchoolVehicle vehicle;
  final int daysPerWeek;
  final bool roundTrip;

  /// Price of one school day for this child (morning + return when round trip).
  final double perDay;

  /// What the guardian pays for the month (four school weeks).
  final double monthly;

  /// True when the monthly minimum raised the calculated price.
  final bool minimumApplied;

  /// Percent off the second child, from the school the admin configured
  /// (`schools.sibling_discount_second`). The literal default mirrors the
  /// migration seed and only applies to a quote built without a school.
  final double siblingDiscountPercent;

  /// Monthly price of the second child of the same family.
  double get siblingMonthly => SchoolPricing.round(
        monthly * (1 - (siblingDiscountPercent.clamp(0, 100) / 100)),
      );
}

/// School-transport pricing, shared by the booking screen, the demo seeds and
/// the tests. Priced per school day: the first [freeKm] are included, every
/// extra kilometre adds [dailyPerKm], a private car adds [sedanFactor] and a
/// round trip adds [roundTripFactor] (the line drives the route twice).
class SchoolPricing {
  const SchoolPricing._();

  static const double dailyBase = 22;
  static const double freeKm = 5;
  static const double dailyPerKm = 3;
  static const double roundTripFactor = 1.8;
  static const double sedanFactor = 1.3;
  static const double minMonthly = 850;
  static const int weeksPerMonth = 4;
  static const int maxDaysPerWeek = 6;

  static double round(double value) => (value * 100).roundToDouble() / 100;

  /// Prices one seat.
  ///
  /// When the school has a catalogue price (`schools.monthly_price`, set in the
  /// admin panel) that price is the monthly figure and the distance formula is
  /// skipped: the panel owns the price. The formula below — and the constants
  /// above — are the fallback for a school the admin has not priced yet, and the
  /// per-day breakdown they produce is still shown so the parent sees the build
  /// up. The sibling discount always comes from the school.
  static SchoolQuote quote({
    required double distanceKm,
    required SchoolVehicle vehicle,
    required int daysPerWeek,
    required bool roundTrip,
    School? school,
  }) {
    final int days = daysPerWeek.clamp(1, maxDaysPerWeek);
    final double km = distanceKm < 0 ? 0 : distanceKm;
    final double extraKm = km > freeKm ? km - freeKm : 0;
    final double factor = (vehicle == SchoolVehicle.sedan ? sedanFactor : 1) *
        (roundTrip ? roundTripFactor : 1);
    final double perDay = round((dailyBase + dailyPerKm * extraKm) * factor);
    final double raw = perDay * days * weeksPerMonth;
    final double siblingDiscount = school?.siblingDiscountSecond ?? 10;
    final bool pricedBySchool = school?.hasCataloguePrice ?? false;
    if (pricedBySchool) {
      return SchoolQuote(
        distanceKm: km,
        vehicle: vehicle,
        daysPerWeek: days,
        roundTrip: roundTrip,
        perDay: perDay,
        monthly: school!.monthlyPrice,
        minimumApplied: false,
        siblingDiscountPercent: siblingDiscount,
      );
    }
    final bool minimumApplied = raw < minMonthly;
    return SchoolQuote(
      distanceKm: km,
      vehicle: vehicle,
      daysPerWeek: days,
      roundTrip: roundTrip,
      perDay: perDay,
      monthly: minimumApplied ? minMonthly : round(raw),
      minimumApplied: minimumApplied,
      siblingDiscountPercent: siblingDiscount,
    );
  }

  /// Resolves «HH:mm» to minutes after midnight, or null when malformed.
  static int? minutesOf(String? value) {
    if (value == null) return null;
    final List<String> parts = value.split(':');
    if (parts.length != 2) return null;
    final int? hour = int.tryParse(parts[0]);
    final int? minute = int.tryParse(parts[1]);
    if (hour == null || minute == null || hour < 0 || hour > 23 || minute < 0 || minute > 59) {
      return null;
    }
    return hour * 60 + minute;
  }

  /// Arabic error for a wrong schedule, or null when it is usable.
  static String? validateSchedule({
    required List<int> days,
    required String morningTime,
    String? returnTime,
    required bool roundTrip,
  }) {
    if (days.isEmpty) return 'اختر يومًا واحدًا على الأقل من أيام الدراسة.';
    final int? morning = minutesOf(morningTime);
    if (morning == null) return 'حدد وقت الانطلاق صباحًا.';
    if (morning < 5 * 60) return 'وقت الانطلاق صباحًا لا يمكن أن يكون قبل 5 صباحًا.';
    if (roundTrip) {
      final int? back = minutesOf(returnTime);
      if (back == null) return 'حدد وقت العودة بعد الظهر.';
      if (back <= morning + 120) return 'وقت العودة لازم يكون بعد الانطلاق بساعتين على الأقل.';
    }
    return null;
  }
}
