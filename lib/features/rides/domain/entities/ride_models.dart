import 'package:material_ui/material_ui.dart';

import '../../../../core/logic/tier_detector.dart';

/// Where a booking starts or ends: a label plus coordinates and the area ids
/// the tier detector needs. Ids stay nullable so a picked "current location"
/// still works before `governorates`/`neighborhoods` load.
@immutable
class RidePlace {
  const RidePlace({
    required this.label,
    required this.lat,
    required this.lng,
    this.governorateId,
    this.governorateName = '',
    this.neighborhoodId,
  });

  static const RidePlace none =
      RidePlace(label: '', lat: 0, lng: 0);

  final String label;
  final double lat;
  final double lng;
  final String? governorateId;
  final String governorateName;
  final String? neighborhoodId;

  bool get isEmpty => label.trim().isEmpty;

  RideLocation get asLocation => RideLocation(
        lat: lat,
        lng: lng,
        governorateId: governorateId,
        neighborhoodId: neighborhoodId,
        address: label,
      );

  Map<String, dynamic> toMap() => <String, dynamic>{
        'lat': lat,
        'lng': lng,
        'address': label,
      };

  @override
  bool operator ==(Object other) =>
      other is RidePlace &&
      other.label == label &&
      other.lat == lat &&
      other.lng == lng &&
      other.governorateId == governorateId &&
      other.neighborhoodId == neighborhoodId;

  @override
  int get hashCode => Object.hash(label, lat, lng, governorateId, neighborhoodId);
}

/// One governorate row of `public.governorates` (migration 0025).
@immutable
class Governorate {
  const Governorate({
    required this.id,
    required this.name,
    this.code = '',
    this.lat,
    this.lng,
    this.sortOrder = 0,
  });

  final String id;
  final String name;
  final String code;
  final double? lat;
  final double? lng;
  final int sortOrder;

  factory Governorate.fromMap(Map<String, dynamic> map) => Governorate(
        id: '${map['id']}',
        name: '${map['name_ar'] ?? map['name'] ?? ''}',
        code: '${map['code'] ?? ''}',
        lat: (map['lat'] as num?)?.toDouble(),
        lng: (map['lng'] as num?)?.toDouble(),
        sortOrder: (map['sort_order'] as num?)?.toInt() ?? 0,
      );

  @override
  bool operator ==(Object other) => other is Governorate && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// One neighborhood row of `public.neighborhoods`.
@immutable
class Neighborhood {
  const Neighborhood({
    required this.id,
    required this.governorateId,
    required this.name,
    this.lat,
    this.lng,
    this.sortOrder = 0,
  });

  final String id;
  final String governorateId;
  final String name;
  final double? lat;
  final double? lng;
  final int sortOrder;

  factory Neighborhood.fromMap(Map<String, dynamic> map) => Neighborhood(
        id: '${map['id']}',
        governorateId: '${map['governorate_id']}',
        name: '${map['name_ar'] ?? map['name'] ?? ''}',
        lat: (map['lat'] as num?)?.toDouble(),
        lng: (map['lng'] as num?)?.toDouble(),
        sortOrder: (map['sort_order'] as num?)?.toInt() ?? 0,
      );

  @override
  bool operator ==(Object other) => other is Neighborhood && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// The five steps the tracking timeline shows, in order.
enum RideStatus { confirmed, accepted, inProgress, arrived, completed, cancelled }

extension RideStatusX on RideStatus {
  String get label => switch (this) {
        RideStatus.confirmed => 'تم تأكيد الطلب',
        RideStatus.accepted => 'قبل الكابتن',
        RideStatus.inProgress => 'الشوارع في الطريق',
        RideStatus.arrived => 'وصل الكابتن',
        RideStatus.completed => 'انتهت الرحلة',
        RideStatus.cancelled => 'ملغية',
      };

  /// Index of the step on the timeline; `-1` for a cancelled ride.
  int get step => switch (this) {
        RideStatus.confirmed => 0,
        RideStatus.accepted => 1,
        RideStatus.inProgress => 2,
        RideStatus.arrived => 3,
        RideStatus.completed => 4,
        RideStatus.cancelled => -1,
      };

  bool get isLive => this != RideStatus.completed && this != RideStatus.cancelled;

  bool get canCancel => this == RideStatus.confirmed || this == RideStatus.accepted;

  /// `requests.status` stored by the backend.
  String get dbValue => switch (this) {
        RideStatus.confirmed => 'searching',
        RideStatus.accepted => 'accepted',
        RideStatus.inProgress => 'in_progress',
        RideStatus.arrived => 'in_progress',
        RideStatus.completed => 'completed',
        RideStatus.cancelled => 'cancelled',
      };

  static RideStatus fromDb(Object? value, {bool arrived = false}) {
    switch ('$value') {
      case 'accepted':
        return RideStatus.accepted;
      case 'in_progress':
        return arrived ? RideStatus.arrived : RideStatus.inProgress;
      case 'completed':
      case 'delivered':
        return RideStatus.completed;
      case 'cancelled':
      case 'expired':
        return RideStatus.cancelled;
      default:
        return RideStatus.confirmed;
    }
  }
}

/// The captain shown on the tracking card.
@immutable
class RideCaptain {
  const RideCaptain({
    this.id = '',
    this.name = 'كابتن',
    this.photoUrl,
    this.rating = 5,
    this.yearsExperience = 0,
    this.verified = false,
    this.vehicleModel = '',
    this.vehicleColor = '',
    this.plate = '',
    this.phone = '',
    this.lat,
    this.lng,
  });

  final String id;
  final String name;
  final String? photoUrl;
  final double rating;
  final int yearsExperience;
  final bool verified;
  final String vehicleModel;
  final String vehicleColor;
  final String plate;
  final String phone;

  /// Last reported position (`trip_locations`), when available.
  final double? lat;
  final double? lng;

  bool get hasPosition => lat != null && lng != null;

  String get vehicleLine {
    final List<String> parts = <String>[
      if (vehicleModel.isNotEmpty) vehicleModel,
      if (vehicleColor.isNotEmpty) vehicleColor,
      if (plate.isNotEmpty) plate,
    ];
    return parts.join(' • ');
  }

  RideCaptain copyWith({double? lat, double? lng}) => RideCaptain(
        id: id,
        name: name,
        photoUrl: photoUrl,
        rating: rating,
        yearsExperience: yearsExperience,
        verified: verified,
        vehicleModel: vehicleModel,
        vehicleColor: vehicleColor,
        plate: plate,
        phone: phone,
        lat: lat ?? this.lat,
        lng: lng ?? this.lng,
      );
}

/// A ride as the four Step 6 screens read it.
@immutable
class Ride {
  const Ride({
    required this.id,
    this.status = RideStatus.confirmed,
    this.tier = RideTier.intra,
    this.from = RidePlace.none,
    this.to = RidePlace.none,
    this.stops = const <RidePlace>[],
    this.vehicleKey = '',
    this.vehicleLabel = '',
    this.paymentMethod = 'cash',
    this.price = 0,
    this.serviceFee = 0,
    this.captain,
    this.pin,
    this.createdAt,
    this.acceptedAt,
    this.arrivedAt,
    this.startedAt,
    this.completedAt,
    this.ratingSubmitted = false,
    this.guestName = '',
    this.guestPhone = '',
    this.femaleOnlyRelaxed = false,
  });

  final String id;
  final RideStatus status;
  final RideTier tier;
  final RidePlace from;
  final RidePlace to;
  final List<RidePlace> stops;
  final String vehicleKey;
  final String vehicleLabel;
  final String paymentMethod;
  final double price;
  final double serviceFee;
  final RideCaptain? captain;

  /// `requests.ride_pin`; shown until the ride completes or is cancelled.
  final String? pin;

  final DateTime? createdAt;
  final DateTime? acceptedAt;
  final DateTime? arrivedAt;
  final DateTime? startedAt;
  final DateTime? completedAt;
  final bool ratingSubmitted;

  /// «الحجز لشخص آخر»: the person travelling when the booking is not for the
  /// account holder (`requests.guest_name` / `guest_phone`). Empty otherwise.
  final String guestName;
  final String guestPhone;

  /// `requests.female_only_relaxed` (0076): she widened *this* ride to every
  /// captain while keeping «سائقة فقط» on for the next ones. Read from the row,
  /// not from the session, so the state survives a restart.
  final bool femaleOnlyRelaxed;

  bool get hasPin => (pin ?? '').trim().isNotEmpty;
  bool get canRate => status == RideStatus.completed && !ratingSubmitted;

  /// True when the captain must reach someone other than the account holder.
  bool get isGuest => guestName.trim().isNotEmpty || guestPhone.trim().isNotEmpty;

  /// The number the captain should dial for this ride.
  String get contactPhone => guestPhone.trim().isNotEmpty ? guestPhone.trim() : (captain?.phone ?? '');

  Ride copyWith({
    RideStatus? status,
    List<RidePlace>? stops,
    RideCaptain? captain,
    String? pin,
    DateTime? acceptedAt,
    DateTime? arrivedAt,
    DateTime? startedAt,
    DateTime? completedAt,
    bool? ratingSubmitted,
    String? guestName,
    String? guestPhone,
    bool? femaleOnlyRelaxed,
  }) =>
      Ride(
        id: id,
        status: status ?? this.status,
        tier: tier,
        from: from,
        to: to,
        stops: stops ?? this.stops,
        vehicleKey: vehicleKey,
        vehicleLabel: vehicleLabel,
        paymentMethod: paymentMethod,
        price: price,
        serviceFee: serviceFee,
        captain: captain ?? this.captain,
        pin: pin ?? this.pin,
        createdAt: createdAt,
        acceptedAt: acceptedAt ?? this.acceptedAt,
        arrivedAt: arrivedAt ?? this.arrivedAt,
        startedAt: startedAt ?? this.startedAt,
        completedAt: completedAt ?? this.completedAt,
        ratingSubmitted: ratingSubmitted ?? this.ratingSubmitted,
        guestName: guestName ?? this.guestName,
        guestPhone: guestPhone ?? this.guestPhone,
        femaleOnlyRelaxed: femaleOnlyRelaxed ?? this.femaleOnlyRelaxed,
      );
}

/// One chat bubble of `public.messages`.
@immutable
class RideMessage {
  const RideMessage({
    required this.id,
    required this.rideId,
    required this.body,
    required this.createdAt,
    this.senderId = '',
    this.mine = false,
  });

  final String id;
  final String rideId;
  final String body;
  final DateTime createdAt;
  final String senderId;
  final bool mine;

  factory RideMessage.fromMap(
    Map<String, dynamic> map, {
    required String myId,
  }) =>
      RideMessage(
        id: '${map['id']}',
        rideId: '${map['order_id'] ?? map['ride_id'] ?? ''}',
        body: '${map['body'] ?? ''}',
        createdAt: DateTime.tryParse('${map['created_at']}')?.toLocal() ?? DateTime.now(),
        senderId: '${map['sender_id'] ?? ''}',
        mine: '${map['sender_id'] ?? ''}' == myId,
      );
}

/// What the rating screen sends.
@immutable
class RideRatingDraft {
  const RideRatingDraft({
    required this.stars,
    this.tags = const <String>[],
    this.tip = 0,
    this.comment,
  });

  final int stars;
  final List<String> tags;
  final double tip;
  final String? comment;

  bool get isValid => stars >= 1 && stars <= 5;

  /// Tags offered as quick multi-select chips.
  static const List<String> allTags = <String>['نظيفة', 'سريع', 'أخلاق', 'آمن', 'موسيقى'];

  /// Tip amounts offered (جنيه).
  static const List<double> tipOptions = <double>[0, 5, 10, 20];
}
