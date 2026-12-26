import '../../../../core/utils/json_utils.dart';
import '../../../../core/l10n/app_ar_strings.dart';

enum TripMode { oneWay, roundTrip, multiStop }

extension TripModeX on TripMode {
  String get label => switch (this) {
        TripMode.oneWay => 'ذهاب فقط',
        TripMode.roundTrip => 'ذهاب وعودة',
        TripMode.multiStop => 'أكثر من وجهة',
      };
  String get apiValue => switch (this) {
        TripMode.oneWay => 'one_way',
        TripMode.roundTrip => 'round_trip',
        TripMode.multiStop => 'multi_stop',
      };
}

class GeoPoint {
  const GeoPoint({required this.lat, required this.lng, this.address = ''});

  final double lat;
  final double lng;
  final String address;

  factory GeoPoint.fromMap(Map<String, dynamic> map, {String addressKey = 'address'}) => GeoPoint(
        lat: Json.dbl(map['lat']),
        lng: Json.dbl(map['lng']),
        address: Json.str(map[addressKey]),
      );

  GeoPoint copyWith({double? lat, double? lng, String? address}) =>
      GeoPoint(lat: lat ?? this.lat, lng: lng ?? this.lng, address: address ?? this.address);

  Map<String, dynamic> toMap() => <String, dynamic>{'lat': lat, 'lng': lng, 'address': address};

  bool get isValid => lat != 0 && lng != 0;
}

enum RequestStatus { draft, searching, offered, accepted, inProgress, completed, cancelled, returned, expired, failed }

extension RequestStatusX on RequestStatus {
  String get label => switch (this) {
        RequestStatus.draft => 'مسودة',
        RequestStatus.searching => 'جارٍ البحث عن كابتن',
        RequestStatus.offered => 'وصلت عروض',
        RequestStatus.accepted => 'تم القبول',
        RequestStatus.inProgress => 'جاري التوصيل',
        RequestStatus.completed => 'انتهاء الرحله',
        RequestStatus.cancelled => 'ملغي',
        // «إرجاع للتعديل»: the admin paused the order and told the customer what
        // to change. It is not cancelled — it resumes where it was.
        RequestStatus.returned => kArabicStrings['orderReturnedForEdit'] ?? '',
        RequestStatus.expired => 'منتهي',
        RequestStatus.failed => 'فشل',
      };

  bool get isOpen =>
      this == RequestStatus.searching || this == RequestStatus.offered || this == RequestStatus.draft;
  bool get isClosed =>
      this == RequestStatus.completed || this == RequestStatus.cancelled || this == RequestStatus.expired || this == RequestStatus.failed;
}

class RideRequest {
  const RideRequest({
    required this.id,
    required this.riderId,
    required this.serviceTypeId,
    required this.pickup,
    this.dropoff,
    this.stops = const <GeoPoint>[],
    this.tripMode = TripMode.oneWay,
    this.notes,
    this.distanceKm = 0,
    this.durationMin = 0,
    this.suggestedPrice = 0,
    this.riderPrice = 0,
    this.scheduledAt,
    this.status = RequestStatus.searching,
    this.variant,
    this.marketOrderId,
    this.paymentMethod = 'cash',
    required this.createdAt,
    this.serviceName = '',
    this.riderName,
    this.riderPhone,
    this.riderRating = 5,
    this.offerCount = 0,
    this.deliveryFee = 0,
    this.itemsSummary,
    this.orderTotal,
    this.paidAmount,
    this.dueAmount,
    this.cancelReason,
  });

  final String id;
  final String riderId;
  final String serviceTypeId;
  final GeoPoint pickup;
  final GeoPoint? dropoff;
  final List<GeoPoint> stops;
  final TripMode tripMode;
  final String? notes;
  final double distanceKm;
  final double durationMin;
  final double suggestedPrice;
  final double riderPrice;
  final DateTime? scheduledAt;
  final RequestStatus status;
  final String? variant;
  final String? marketOrderId;

  /// 'cash', 'wallet' or 'card' — checked at checkout and stored with the
  /// request so the trip and its settlement agree with what the rider chose.
  final String paymentMethod;

  final DateTime createdAt;

  // joined / denormalised read-only fields
  final String serviceName;
  final String? riderName;
  final String? riderPhone;
  final double riderRating;
  final int offerCount;
  final double deliveryFee;
  final String? itemsSummary;

  /// Kitchen deliveries: what the order costs, what was paid online, and
  /// the cash the captain takes at the door. Null on every other kind of
  /// request, and on any row written before dispatch started copying them.
  final double? orderTotal;
  final double? paidAmount;
  final double? dueAmount;

  /// The order is settled at the door: the card must say «مدفوع بالكامل»
  /// rather than a zero to collect.
  bool get paidInFull => dueAmount != null && dueAmount! <= 0;

  /// Why it closed when the rider did not close it. `no_captain` is the expiry
  /// sweep: the window passed with nobody accepting. Null for every other close.
  final String? cancelReason;

  /// Expired is stored as `cancelled` plus this reason, so the card must not
  /// call it «ملغي»: that word blames the rider for the system finding nobody.
  bool get expiredWithoutCaptain =>
      status == RequestStatus.cancelled && cancelReason == 'no_captain';

  bool get isScheduled => scheduledAt != null && scheduledAt!.isAfter(DateTime.now());
  double get offeredPrice => riderPrice > 0 ? riderPrice : suggestedPrice;

  factory RideRequest.fromMap(Map<String, dynamic> map) {
    final Map<String, dynamic> service = Json.map(map['service_type']);
    return RideRequest(
      id: Json.str(map['id']),
      riderId: Json.str(map['rider_id']),
      serviceTypeId: Json.str(map['service_type_id']),
      pickup: GeoPoint(
        lat: Json.dbl(map['pickup_lat']),
        lng: Json.dbl(map['pickup_lng']),
        address: Json.str(map['pickup_address']),
      ),
      dropoff: map['drop_lat'] == null
          ? null
          : GeoPoint(
              lat: Json.dbl(map['drop_lat']),
              lng: Json.dbl(map['drop_lng']),
              address: Json.str(map['drop_address']),
            ),
      stops: Json.maps(map['stops_json'])
          .map((s) => GeoPoint.fromMap(s))
          .where((GeoPoint p) => p.isValid)
          .toList(),
      tripMode: switch (Json.str(map['trip_mode'], 'one_way')) {
        'round_trip' => TripMode.roundTrip,
        'multi_stop' => TripMode.multiStop,
        _ => TripMode.oneWay,
      },
      notes: Json.strOrNull(map['notes']),
      distanceKm: Json.dbl(map['distance_km']),
      durationMin: Json.dbl(map['duration_min']),
      suggestedPrice: Json.dbl(map['suggested_price']),
      riderPrice: Json.dbl(map['rider_price']),
      scheduledAt: Json.dateOrNull(map['scheduled_at']),
      status: enumByName(RequestStatus.values, _statusName(map['status']), RequestStatus.searching),
      variant: Json.strOrNull(map['variant']),
      marketOrderId: Json.strOrNull(map['market_order_id']),
      paymentMethod: Json.str(map['payment_method'], 'cash'),
      createdAt: Json.date(map['created_at']),
      cancelReason: map['cancel_reason'] as String?,
      serviceName: Json.str(service['name']),
      riderName: Json.strOrNull(map['rider_name'] ?? Json.map(map['rider'])['name']),
      riderPhone: Json.strOrNull(map['rider_phone'] ?? Json.map(map['rider'])['phone']),
      riderRating: Json.dbl(Json.map(map['rider'])['rating'], 5),
      offerCount: Json.integer(map['offer_count']),
      deliveryFee: Json.dbl(map['delivery_fee']),
      itemsSummary: Json.strOrNull(map['items_summary']),
      orderTotal: map['order_total'] == null ? null : Json.dbl(map['order_total']),
      paidAmount: map['paid_amount'] == null ? null : Json.dbl(map['paid_amount']),
      dueAmount: map['due_amount'] == null ? null : Json.dbl(map['due_amount']),
    );
  }

  static String _statusName(Object? raw) => switch (raw?.toString()) {
        'in_progress' => 'inProgress',
        _ => Json.str(raw, 'searching'),
      };

  Map<String, dynamic> toInsert({String? serviceTypeId}) => <String, dynamic>{
        'rider_id': riderId,
        'service_type_id': serviceTypeId ?? this.serviceTypeId,
        'variant': variant,
        'pickup_lat': pickup.lat,
        'pickup_lng': pickup.lng,
        'pickup_address': pickup.address,
        'drop_lat': dropoff?.lat,
        'drop_lng': dropoff?.lng,
        'drop_address': dropoff?.address,
        'stops_json': stops.map((GeoPoint p) => p.toMap()).toList(),
        'trip_mode': tripMode.apiValue,
        'notes': notes,
        'distance_km': distanceKm,
        'duration_min': durationMin,
        'rider_price': riderPrice,
        'scheduled_at': scheduledAt?.toUtc().toIso8601String(),
        'status': status == RequestStatus.draft ? 'draft' : 'searching',
        'market_order_id': marketOrderId,
        'payment_method': paymentMethod,
      };

  RideRequest copyWith({
    RequestStatus? status,
    double? riderPrice,
    double? suggestedPrice,
    double? distanceKm,
    double? durationMin,
    int? offerCount,
    String? serviceName,
  }) =>
      RideRequest(
        id: id,
        riderId: riderId,
        serviceTypeId: serviceTypeId,
        pickup: pickup,
        dropoff: dropoff,
        stops: stops,
        tripMode: tripMode,
        notes: notes,
        distanceKm: distanceKm ?? this.distanceKm,
        durationMin: durationMin ?? this.durationMin,
        suggestedPrice: suggestedPrice ?? this.suggestedPrice,
        riderPrice: riderPrice ?? this.riderPrice,
        scheduledAt: scheduledAt,
        status: status ?? this.status,
        variant: variant,
        marketOrderId: marketOrderId,
        paymentMethod: paymentMethod,
        createdAt: createdAt,
        serviceName: serviceName ?? this.serviceName,
        riderName: riderName,
        riderPhone: riderPhone,
        riderRating: riderRating,
        offerCount: offerCount ?? this.offerCount,
        deliveryFee: deliveryFee,
        itemsSummary: itemsSummary,
        orderTotal: orderTotal,
        paidAmount: paidAmount,
        dueAmount: dueAmount,
      );
}
