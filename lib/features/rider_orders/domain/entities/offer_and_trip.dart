import '../../../../core/utils/json_utils.dart';

enum OfferStatus { pending, accepted, rejected, withdrawn, expired }

class DriverOffer {
  const DriverOffer({
    required this.id,
    required this.requestId,
    required this.captainId,
    required this.price,
    this.etaMinutes = 10,
    this.status = OfferStatus.pending,
    this.createdAt,
    this.captainName,
    this.captainPhoto,
    this.captainRating = 5,
    this.captainTrips = 0,
    this.distanceKm = 0,
    this.vehicleLabel,
  });

  final String id;
  final String requestId;
  final String captainId;
  final double price;
  final int etaMinutes;
  final OfferStatus status;
  final DateTime? createdAt;
  final String? captainName;
  final String? captainPhoto;
  final double captainRating;
  final int captainTrips;
  final double distanceKm;
  final String? vehicleLabel;

  factory DriverOffer.fromMap(Map<String, dynamic> map) {
    final Map<String, dynamic> captain = Json.map(map['captain']);
    final Map<String, dynamic> profile = Json.map(map['captain_profile'] ?? captain['captain_profiles']);
    final List<Map<String, dynamic>> vehicles = Json.maps(map['vehicles'] ?? captain['vehicles']);
    final Map<String, dynamic>? vehicle = vehicles.isEmpty ? null : vehicles.first;
    return DriverOffer(
      id: Json.str(map['id']),
      requestId: Json.str(map['request_id']),
      captainId: Json.str(map['captain_id']),
      price: Json.dbl(map['price']),
      etaMinutes: Json.integer(map['eta_minutes'], 10),
      status: enumByName(OfferStatus.values, map['status'], OfferStatus.pending),
      createdAt: Json.dateOrNull(map['created_at']),
      captainName: Json.strOrNull(captain['name']),
      captainPhoto: Json.strOrNull(captain['photo_url']),
      captainRating: Json.dbl(captain['rating'], 5),
      captainTrips: Json.integer(profile['trips_count']),
      distanceKm: Json.dbl(map['distance_km']),
      vehicleLabel: vehicle == null
          ? null
          : '${Json.str(vehicle['brand'])} ${Json.str(vehicle['model'])} • ${Json.str(vehicle['plate'])}',
    );
  }
}

enum TripStatus { accepted, arriving, arrived, started, delivered, completed, cancelled }

extension TripStatusX on TripStatus {
  String get label => switch (this) {
        TripStatus.accepted => 'تم القبول',
        TripStatus.arriving => 'في الطريق إليك',
        TripStatus.arrived => 'وصل نقطة الالتقاء',
        TripStatus.started => 'جاري التوصيل',
        TripStatus.delivered => 'تم الوصول',
        TripStatus.completed => 'مكتملة',
        TripStatus.cancelled => 'ملغاة',
      };

  /// 0..4 index used by the tracking timeline.
  int get step => switch (this) {
        TripStatus.accepted => 0,
        TripStatus.arriving => 1,
        TripStatus.arrived => 2,
        TripStatus.started => 3,
        TripStatus.delivered => 4,
        TripStatus.completed => 4,
        TripStatus.cancelled => -1,
      };
}

class CaptainInfo {
  const CaptainInfo({
    required this.id,
    this.name,
    this.phone,
    this.photoUrl,
    this.rating = 5,
    this.trips = 0,
    this.vehicleLabel,
    this.plate,
  });

  final String id;
  final String? name;
  final String? phone;
  final String? photoUrl;
  final double rating;
  final int trips;
  final String? vehicleLabel;
  final String? plate;

  factory CaptainInfo.fromMap(Map<String, dynamic> map) => CaptainInfo(
        id: Json.str(map['id']),
        name: Json.strOrNull(map['name']),
        phone: Json.strOrNull(map['phone']),
        photoUrl: Json.strOrNull(map['photo_url']),
        rating: Json.dbl(map['rating'], 5),
        trips: Json.integer(map['trips_count']),
        vehicleLabel: Json.strOrNull(map['vehicle_label']),
        plate: Json.strOrNull(map['plate']),
      );

  static const CaptainInfo empty = CaptainInfo(id: '');
}

class Trip {
  const Trip({
    required this.id,
    required this.requestId,
    required this.captainId,
    this.status = TripStatus.accepted,
    this.finalPrice = 0,
    this.commissionRate = 10,
    this.commissionAmount = 0,
    this.distanceKm = 0,
    this.durationMin = 0,
    this.acceptedAt,
    this.arrivedAt,
    this.startedAt,
    this.completedAt,
    this.riderRated = false,
    this.captainRated = false,
    this.myRatingStars,
    this.myRatingStatus,
    this.cancelReason,
    this.captain = CaptainInfo.empty,
    this.riderName,
    this.riderPhone,
    this.pickupAddress,
    this.dropAddress,
    this.pickupLat,
    this.pickupLng,
    this.dropLat,
    this.dropLng,
    this.serviceName,
    this.notes,
    this.variant,
    this.paymentMethod,
    this.stops = const <String>[],
    this.riderAverageRating,
  });

  final String id;
  final String requestId;
  final String captainId;
  final TripStatus status;
  final double finalPrice;
  final double commissionRate;
  final double commissionAmount;
  final double distanceKm;
  final double durationMin;
  final DateTime? acceptedAt;
  final DateTime? arrivedAt;
  final DateTime? startedAt;
  final DateTime? completedAt;
  /// Whether the customer has rated this trip — `trips.rider_rated`.
  ///
  /// A boolean, not the star: the star lives in `ratings`, where the rated
  /// person cannot read it, and it is deliberately absent from the trip row
  /// (20270356). This is all the app needs from the row: whether to ask.
  final bool riderRated;

  /// The same for the captain's half — `trips.captain_rated`.
  final bool captainRated;

  /// The captain's own star, read from his own `ratings` row for this trip.
  ///
  /// Only ever his own: the embed rides on `ratings`, whose read policy is the
  /// author, the admin and the reviewer, so the payload cannot carry the
  /// customer's verdict on him. Null when the read did not ask for it.
  final int? myRatingStars;

  /// `pending` / `approved` / `rejected` for [myRatingStars], when the read
  /// asked for it.
  final String? myRatingStatus;
  final String? cancelReason;
  final CaptainInfo captain;
  final String? riderName;
  final String? riderPhone;
  final String? pickupAddress;
  final String? dropAddress;

  /// The two ends as `requests.pickup_lat/lng` and `requests.drop_lat/lng`
  /// carry them — the points the customer picked on the map, not the words he
  /// typed under them. Null when the request never got a pin, which is what a
  /// hand-typed address looks like; the record then shows the words alone
  /// rather than a pin dropped on a guessed spot.
  final double? pickupLat;
  final double? pickupLng;
  final double? dropLat;
  final double? dropLng;
  final String? serviceName;
  final String? notes;

  /// `requests.variant`, as the row carries it. `dispatch_kitchen_order_internal`
  /// writes `'kitchen'` when it turns a kitchen order into a delivery, so this is
  /// the field that already distinguishes one — the cook panel knows an order is
  /// a kitchen order because it reads `kitchen_orders`, and the captain's trip
  /// only knows it through this.
  ///
  /// It arrives inside the `request` object the trip read already embeds; the
  /// column was in `_requestColumns` before this screen existed, so nothing had
  /// to be widened on the server to answer the question.
  final String? variant;

  /// `requests.payment_method` — `cash`, `wallet` or `card`, as the rider chose
  /// it. The column has carried this since 0014; it only had to be read through
  /// the request, because a trip row has no payment method of its own.
  final String? paymentMethod;

  /// The addresses of `requests.stops_json`, in order, without the first and
  /// last leg. Empty for a one-way trip, which is most of them.
  final List<String> stops;

  /// The rider's standing average from `users.rating` — his reputation, not his
  /// verdict on this trip (that is [riderRated]). Null when the read could not
  /// include the rider.
  final double? riderAverageRating;

  /// Whether the row carries a pin for the pickup — a real coordinate pair,
  /// not a zero a failed insert left behind.
  bool get hasPickupPoint =>
      pickupLat != null && pickupLng != null && (pickupLat != 0 || pickupLng != 0);

  /// The same for the destination. A trip can have one without the other: the
  /// customer pinned the pickup and typed the destination.
  bool get hasDropPoint =>
      dropLat != null && dropLng != null && (dropLat != 0 || dropLng != 0);

  /// A kitchen delivery, which is collected from a cook and delivered to a
  /// customer — the one case where the captain needs the two numbers and the
  /// total to collect.
  bool get isKitchenDelivery => variant == 'kitchen';

  bool get isFinished =>
      completedAt != null ||
      status == TripStatus.completed ||
      status == TripStatus.cancelled;

  /// The trip stage when the payload has no `status` field.
  ///
  /// `trips` gained a `status` column in 0057; before that — and for any cached
  /// or hand-built payload — the stage can only be read from the timestamps the
  /// transitions wrote. This is the same order the migration used to backfill,
  /// newest first. Without it every trip looked `accepted` forever, which is
  /// exactly why «لقد وصلت» redrew the same screen.
  static TripStatus _stageFromTimestamps(Map<String, dynamic> map) {
    if (map['cancel_reason'] != null) return TripStatus.cancelled;
    if (map['completed_at'] != null) return TripStatus.completed;
    if (map['started_at'] != null) return TripStatus.started;
    if (map['arrived_at'] != null) return TripStatus.arrived;
    return TripStatus.accepted;
  }

  bool get needsRating => status == TripStatus.completed && !riderRated;

  factory Trip.fromMap(Map<String, dynamic> map) {
    final Map<String, dynamic> captain = Json.map(map['captain']);
    final List<Map<String, dynamic>> vehicles = Json.maps(captain['vehicles']);
    final Map<String, dynamic>? vehicle = vehicles.isEmpty ? null : vehicles.first;
    final Map<String, dynamic> request = Json.map(map['request']);
    // The captain's own rating row, when the read embedded it (`rating:ratings(
    // stars, status)`). `ratings` is one-to-many from the trip, so it arrives as
    // a list — and RLS makes that list at most his own row.
    final List<Map<String, dynamic>> myRatings = Json.maps(map['rating']);
    final Map<String, dynamic> myRating =
        myRatings.isEmpty ? const <String, dynamic>{} : myRatings.first;
    // The rider hangs off the request (`requests.rider_id`), which is the only
    // foreign key on the row that points at a customer: `trips` itself has one
    // FK to `users` and it is `captain_id`, so an embed written on the trip can
    // only ever answer with the captain. A payload that still carries `rider` at
    // the top level is read as before.
    final Map<String, dynamic> rider = Json.map(map['rider'] ?? request['rider']);
    return Trip(
      id: Json.str(map['id']),
      requestId: Json.str(map['request_id']),
      captainId: Json.str(map['captain_id']),
      status: enumByName(TripStatus.values, map['status'], _stageFromTimestamps(map)),
      finalPrice: Json.dbl(map['final_price']),
      commissionRate: Json.dbl(map['commission_rate'], 10),
      commissionAmount: Json.dbl(map['commission_amount']),
      distanceKm: Json.dbl(map['distance_km']),
      durationMin: Json.dbl(map['duration_min']),
      acceptedAt: Json.dateOrNull(map['accepted_at']),
      arrivedAt: Json.dateOrNull(map['arrived_at']),
      startedAt: Json.dateOrNull(map['started_at']),
      completedAt: Json.dateOrNull(map['completed_at']),
      // `rider_rating` / `captain_rating` are gone from the payload (20270356):
      // the stars live in `ratings`. The old column is still read as a fallback
      // so a cached payload keeps its answer; it is the caller's own side only.
      riderRated: Json.boolean(map['rider_rated']) || map['rider_rating'] != null,
      captainRated: Json.boolean(map['captain_rated']) || map['captain_rating'] != null,
      myRatingStars: Json.integerOrNull(myRating['stars']),
      myRatingStatus: Json.strOrNull(myRating['status']),
      cancelReason: Json.strOrNull(map['cancel_reason']),
      captain: captain.isEmpty
          ? CaptainInfo.empty
          : CaptainInfo(
              id: Json.str(captain['id']),
              name: Json.strOrNull(captain['name']),
              phone: Json.strOrNull(captain['phone']),
              photoUrl: Json.strOrNull(captain['photo_url']),
              rating: Json.dbl(captain['rating'], 5),
              trips: Json.integer(
                captain['trips_count'] ?? Json.map(captain['captain_profiles'])['trips_count'],
              ),
              vehicleLabel: Json.strOrNull(captain['vehicle_label']) ??
                  (vehicle == null
                      ? null
                      : '${Json.str(vehicle['brand'])} ${Json.str(vehicle['model'])}'),
              plate: Json.strOrNull(captain['plate'] ?? (vehicle == null ? null : vehicle['plate'])),
            ),
      riderName: Json.strOrNull(rider['name']),
      riderPhone: Json.strOrNull(rider['phone']),
      riderAverageRating: rider['rating'] == null ? null : Json.dbl(rider['rating']),
      pickupAddress: Json.strOrNull(request['pickup_address']),
      dropAddress: Json.strOrNull(request['drop_address']),
      pickupLat: Json.dblOrNull(request['pickup_lat']),
      pickupLng: Json.dblOrNull(request['pickup_lng']),
      dropLat: Json.dblOrNull(request['drop_lat']),
      dropLng: Json.dblOrNull(request['drop_lng']),
      serviceName: Json.strOrNull(Json.map(request['service_type'])['name']),
      variant: Json.strOrNull(request['variant']),
      notes: Json.strOrNull(request['notes']),
      paymentMethod: Json.strOrNull(request['payment_method']),
      stops: Json.maps(request['stops_json'])
          .map((Map<String, dynamic> stop) => Json.str(stop['address']))
          .where((String address) => address.isNotEmpty)
          .toList(),
    );
  }

  Trip copyWith({
    TripStatus? status,
    bool? riderRated,
    bool? captainRated,
    int? myRatingStars,
    double? finalPrice,
    DateTime? completedAt,
  }) =>
      Trip(
        id: id,
        requestId: requestId,
        captainId: captainId,
        status: status ?? this.status,
        finalPrice: finalPrice ?? this.finalPrice,
        commissionRate: commissionRate,
        commissionAmount: commissionAmount,
        distanceKm: distanceKm,
        durationMin: durationMin,
        acceptedAt: acceptedAt,
        arrivedAt: arrivedAt,
        startedAt: startedAt,
        completedAt: completedAt ?? this.completedAt,
        riderRated: riderRated ?? this.riderRated,
        captainRated: captainRated ?? this.captainRated,
        myRatingStars: myRatingStars ?? this.myRatingStars,
        myRatingStatus: myRatingStatus,
        cancelReason: cancelReason,
        captain: captain,
        riderName: riderName,
        riderPhone: riderPhone,
        pickupAddress: pickupAddress,
        dropAddress: dropAddress,
        pickupLat: pickupLat,
        pickupLng: pickupLng,
        dropLat: dropLat,
        dropLng: dropLng,
        serviceName: serviceName,
        notes: notes,
        variant: variant,
        paymentMethod: paymentMethod,
        stops: stops,
        riderAverageRating: riderAverageRating,
      );
}
