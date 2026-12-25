import 'package:material_ui/material_ui.dart';

import '../../../../core/logic/tier_detector.dart';
import '../../../rides/domain/entities/ride_models.dart';

/// The steps a shipment moves through, in order.
///
/// These are the stages the database itself writes: `captain_accept_shipment`
/// sets `assigned`, `captain_pickup_shipment` sets `picked_up`, and delivery
/// (`captain_deliver_shipment` / `captain_collect_cod`) closes the row. Both
/// tiers walk the same four steps, because a parcel has the same journey
/// whatever its size.
///
/// `inTransit` and `outForDelivery` are the two stages a parcel passes through
/// after pickup, and 20270168 gives each of them its own function, so the
/// courier moves a parcel along the line rather than jumping from «استلمت» to
/// «سلّمت». A row written before that migration can still carry `at_hub`; it
/// reads as `inTransit` in [ShipmentStatus.fromDb], because the parcel it
/// describes is on the road and the state itself no longer exists.
enum ShipmentStatus {
  pending,
  assigned,
  pickedUp,
  inTransit,
  outForDelivery,
  returning,
  delivered,
  cancelled,
}

extension ShipmentStatusX on ShipmentStatus {
  String get label => switch (this) {
        ShipmentStatus.pending => 'بانتظار الناقل',
        ShipmentStatus.assigned => 'مع المندوب',
        ShipmentStatus.pickedUp => 'تم استلام الشحنة',
        ShipmentStatus.inTransit => 'في الطريق إلى المستلم',
        ShipmentStatus.outForDelivery => 'قربت من المستلم',
        ShipmentStatus.returning => 'راجع للراسل',
        ShipmentStatus.delivered => 'تم التسليم',
        ShipmentStatus.cancelled => 'ملغية',
      };

  String get description => switch (this) {
        ShipmentStatus.pending => 'نبحث عن ناقل مناسب لشحنتك',
        ShipmentStatus.assigned => 'قبل المندوب الطلب وهو في طريقه لاستلام الشحنة',
        ShipmentStatus.pickedUp => 'الناقل استلم الشحنة من نقطة الانطلاق',
        ShipmentStatus.inTransit => 'المندوب مشي بالشحنة وهي في الطريق إلى المستلم',
        ShipmentStatus.outForDelivery => 'المندوب قرب من عنوان التسليم وبيسلّم الشحنة',
        ShipmentStatus.returning => 'المندوب بيرجّع الشحنة للراسل',
        ShipmentStatus.delivered => 'وصلت الشحنة إلى المستلم',
        ShipmentStatus.cancelled => 'أُلغيت الشحنة',
      };

  /// Value stored in `shipments.status` / `shipment_checkpoints.status`.
  String get dbValue => switch (this) {
        ShipmentStatus.pending => 'pending',
        ShipmentStatus.assigned => 'assigned',
        ShipmentStatus.pickedUp => 'picked_up',
        ShipmentStatus.inTransit => 'in_transit',
        ShipmentStatus.outForDelivery => 'out_for_delivery',
        ShipmentStatus.returning => 'returning',
        ShipmentStatus.delivered => 'delivered',
        ShipmentStatus.cancelled => 'cancelled',
      };

  bool get isLive => this != ShipmentStatus.delivered && this != ShipmentStatus.cancelled;

  /// A parcel can be cancelled only while nobody has taken it.
  ///
  /// The moment a courier accepts (`assigned`) the parcel has a carrier, and for
  /// a wallet parcel his money has already moved: `cancelShipment` only writes a
  /// status and a reason, it refunds nothing, so a cancel button there would be a
  /// promise the app cannot keep. Once he is carrying it (`picked_up`) it is a
  /// support case, not a button.
  bool get canCancel => this == ShipmentStatus.pending;

  static ShipmentStatus fromDb(Object? value) {
    switch ('$value') {
      case 'picked_up':
      case 'pickedUp':
        return ShipmentStatus.pickedUp;
      case 'in_transit':
      case 'inTransit':
        return ShipmentStatus.inTransit;
      // A row written before 20270168 can still say 'at_hub'. The state is
      // gone from the model because a hub is a change of custody, not a
      // status — but the parcel it describes is on the road, so it reads as
      // in_transit rather than falling through to pending.
      case 'at_hub':
      case 'atHub':
        return ShipmentStatus.inTransit;
      case 'out_for_delivery':
      case 'outForDelivery':
        return ShipmentStatus.outForDelivery;
      case 'returning':
        return ShipmentStatus.returning;
      case 'delivered':
      case 'completed':
        return ShipmentStatus.delivered;
      case 'cancelled':
      case 'expired':
        return ShipmentStatus.cancelled;
      // 0054 adds `assigned` for the auction step, and it is a stage of its own:
      // a parcel that a courier has accepted is no longer waiting for one, and
      // showing it as `pending` is what made the screen look stuck.
      case 'assigned':
        return ShipmentStatus.assigned;
      default:
        return ShipmentStatus.pending;
    }
  }
}

/// How the freight value is settled between the captain, the platform and the
/// recipient (migration 0054, `shipments.payment_status`).
enum ShipmentPaymentStatus { pending, paidToPlatform, codToCarrier, codCollected, refunded }

extension ShipmentPaymentStatusX on ShipmentPaymentStatus {
  String get dbValue => switch (this) {
        ShipmentPaymentStatus.pending => 'pending',
        ShipmentPaymentStatus.paidToPlatform => 'paid_to_platform',
        ShipmentPaymentStatus.codToCarrier => 'cod_to_carrier',
        ShipmentPaymentStatus.codCollected => 'cod_collected',
        ShipmentPaymentStatus.refunded => 'refunded',
      };

  String get label => switch (this) {
        ShipmentPaymentStatus.pending => 'بانتظار دفع الكابتن',
        ShipmentPaymentStatus.paidToPlatform => 'مدفوعة للمنصة',
        ShipmentPaymentStatus.codToCarrier => 'الدفع عند الاستلام',
        ShipmentPaymentStatus.codCollected => 'تم تحصيل المبلغ',
        ShipmentPaymentStatus.refunded => 'مستردّة',
      };

  /// The captain still owes the platform for this shipment.
  bool get awaitsPayment => this == ShipmentPaymentStatus.pending;

  /// The recipient pays the captain on delivery.
  bool get isCod =>
      this == ShipmentPaymentStatus.codToCarrier || this == ShipmentPaymentStatus.codCollected;

  static ShipmentPaymentStatus fromDb(Object? value) {
    for (final ShipmentPaymentStatus status in ShipmentPaymentStatus.values) {
      if (status.dbValue == '$value') return status;
    }
    return ShipmentPaymentStatus.pending;
  }
}

/// Which side pays for the freight (0054, `shipments.payment_channel`).
enum ShipmentPaymentChannel { wallet, cod }

extension ShipmentPaymentChannelX on ShipmentPaymentChannel {
  String get dbValue => name;

  String get label => switch (this) {
        ShipmentPaymentChannel.wallet => 'محفظة الكابتن',
        ShipmentPaymentChannel.cod => 'الدفع عند الاستلام',
      };

  static ShipmentPaymentChannel? fromDb(Object? value) {
    for (final ShipmentPaymentChannel channel in ShipmentPaymentChannel.values) {
      if (channel.dbValue == '$value') return channel;
    }
    return null;
  }
}

/// Which checkpoints a tier walks through. The tracking screen renders exactly
/// this list, so an `intra` parcel never shows an empty hub step.
class ShipmentTimeline {
  const ShipmentTimeline._();

  /// The parcel's six stages, the same for every tier.
  ///
  /// Six, not four, since 20270168 gave `in_transit` and `out_for_delivery`
  /// functions of their own: a timeline that skipped them would let a courier
  /// move a parcel through stages the person waiting for it never sees.
  static List<ShipmentStatus> forTier(RideTier tier) => const <ShipmentStatus>[
        ShipmentStatus.pending,
        ShipmentStatus.assigned,
        ShipmentStatus.pickedUp,
        ShipmentStatus.inTransit,
        ShipmentStatus.outForDelivery,
        ShipmentStatus.delivered,
      ];

  /// Index of [status] on the tier's timeline; `-1` for a cancelled shipment.
  ///
  /// A status the timeline does not carry (`in_transit`, `out_for_delivery`)
  /// sits at the pickup step: the parcel is with the courier
  /// either way, and returning `-1` would blank the whole timeline.
  static int indexOf(ShipmentStatus status, RideTier tier) {
    if (status == ShipmentStatus.cancelled) return -1;
    final List<ShipmentStatus> steps = forTier(tier);
    final int index = steps.indexOf(status);
    if (index >= 0) return index;
    return steps.indexOf(ShipmentStatus.pickedUp);
  }
}

/// The four package chips of the booking form.
enum ShipmentSize { document, small, medium, large }

extension ShipmentSizeX on ShipmentSize {
  String get label => switch (this) {
        ShipmentSize.document => 'مستند',
        ShipmentSize.small => 'صغير',
        ShipmentSize.medium => 'متوسط',
        ShipmentSize.large => 'كبير',
      };

  String get description => switch (this) {
        ShipmentSize.document => 'حتى 0.5 كجم',
        ShipmentSize.small => 'حتى 5 كجم',
        ShipmentSize.medium => 'حتى 20 كجم',
        ShipmentSize.large => 'حتى 100 كجم',
      };

  IconData get icon => switch (this) {
        ShipmentSize.document => Icons.description_rounded,
        ShipmentSize.small => Icons.inventory_2_rounded,
        ShipmentSize.medium => Icons.local_shipping_rounded,
        ShipmentSize.large => Icons.warehouse_rounded,
      };

  /// Added to the distance fare before the tier multiplier.
  double get surcharge => switch (this) {
        ShipmentSize.document => 0,
        ShipmentSize.small => 5,
        ShipmentSize.medium => 15,
        ShipmentSize.large => 35,
      };

  String get dbValue => name;

  static ShipmentSize fromDb(Object? value) {
    for (final ShipmentSize size in ShipmentSize.values) {
      if (size.name == '$value') return size;
    }
    return ShipmentSize.medium;
  }
}

/// One optional service of the booking form.
@immutable
class ShipmentAddOn {
  const ShipmentAddOn({
    required this.key,
    required this.label,
    required this.description,
    required this.icon,
    this.fixedFee = 0,
    this.percentFee = 0,
    this.tiers = const <RideTier>[],
    this.defaultOn = false,
  });

  final String key;
  final String label;
  final String description;
  final IconData icon;

  /// Flat amount in جنيه, added after the tier multiplier.
  final double fixedFee;

  /// Fraction of the tier-adjusted subtotal (0.01 = 1%).
  final double percentFee;

  /// Empty = available on every tier.
  final List<RideTier> tiers;

  /// Selected when the form first opens.
  final bool defaultOn;

  bool availableFor(RideTier tier) => tiers.isEmpty || tiers.contains(tier);

  /// The same add-on with the fees the admin saved.
  ShipmentAddOn withFees({required double fixedFee, required double percentFee}) =>
      ShipmentAddOn(
        key: key,
        label: label,
        description: description,
        icon: icon,
        fixedFee: fixedFee,
        percentFee: percentFee,
        tiers: tiers,
        defaultOn: defaultOn,
      );
}

class ShipmentAddOnCatalog {
  const ShipmentAddOnCatalog._();

  static const ShipmentAddOn insurance = ShipmentAddOn(
    key: 'insurance',
    label: 'تأمين شامل',
    description: 'يغطي حتى 5000 ج في حال التلف أو الفقد',
    icon: Icons.verified_user_rounded,
    fixedFee: 15,
    defaultOn: true,
  );

  static const ShipmentAddOn express = ShipmentAddOn(
    key: 'express',
    label: 'توصيل سريع',
    description: 'خلال 90 دقيقة داخل المدينة',
    icon: Icons.bolt_rounded,
    fixedFee: 25,
    tiers: <RideTier>[RideTier.intra],
  );

  static const ShipmentAddOn proof = ShipmentAddOn(
    key: 'proof',
    label: 'إثبات تسليم',
    description: 'صورة وتوقيع المستلم عند التسليم',
    icon: Icons.assignment_turned_in_rounded,
    fixedFee: 5,
    defaultOn: true,
  );

  static const ShipmentAddOn cooling = ShipmentAddOn(
    key: 'cooling',
    label: 'تبريد',
    description: 'صندوق مبرّد للمواد الحساسة',
    icon: Icons.ac_unit_rounded,
    fixedFee: 40,
  );

  static const ShipmentAddOn cashOnDelivery = ShipmentAddOn(
    key: 'cod',
    label: 'الدفع عند الاستلام',
    description: 'نحصّل المبلغ من المستلم (+1%)',
    icon: Icons.payments_rounded,
    percentFee: 0.01,
    tiers: <RideTier>[RideTier.inter, RideTier.travel],
  );

  /// The built-in catalogue: labels, descriptions, tiers and the fees the app
  /// ships with. The fees are **fallbacks**; the admin panel owns them through
  /// `app_settings.shipment_addons` ([applyFees]).
  static const List<ShipmentAddOn> all = <ShipmentAddOn>[
    insurance,
    express,
    proof,
    cooling,
    cashOnDelivery,
  ];

  static Map<String, ({double fixedFee, double percentFee})> _fees =
      const <String, ({double fixedFee, double percentFee})>{};

  /// Applies the admin's fees. A key the admin never saved keeps the built-in
  /// amount, so a new add-on in a later release still shows a price.
  static void applyFees(Map<String, ({double fixedFee, double percentFee})> fees) => _fees = fees;

  static void resetFees() =>
      _fees = const <String, ({double fixedFee, double percentFee})>{};

  static ShipmentAddOn _priced(ShipmentAddOn addOn) {
    final ({double fixedFee, double percentFee})? saved = _fees[addOn.key];
    if (saved == null) return addOn;
    return addOn.withFees(fixedFee: saved.fixedFee, percentFee: saved.percentFee);
  }

  /// The add-ons offered for a tier, in display order, with the admin's fees.
  static List<ShipmentAddOn> forTier(RideTier tier) => <ShipmentAddOn>[
        for (final ShipmentAddOn addOn in all)
          if (addOn.availableFor(tier)) _priced(addOn),
      ];

  static ShipmentAddOn? byKey(String key) {
    for (final ShipmentAddOn addOn in all) {
      if (addOn.key == key) return _priced(addOn);
    }
    return null;
  }

  /// Keys switched on when the form opens for [tier].
  static Set<String> defaultsFor(RideTier? tier) {
    if (tier == null) {
      return <String>{for (final ShipmentAddOn addOn in all) if (addOn.defaultOn) addOn.key};
    }
    return <String>{
      for (final ShipmentAddOn addOn in all)
        if (addOn.defaultOn && addOn.availableFor(tier)) addOn.key,
    };
  }
}

/// The carrier (ناقل) shown on the tracking card.
@immutable
class ShipmentCarrier {
  const ShipmentCarrier({
    this.id = '',
    this.name = 'ناقل',
    this.photoUrl,
    this.rating = 5,
    this.vehicleModel = '',
    this.plate = '',
    this.phone = '',
    this.lat,
    this.lng,
  });

  final String id;
  final String name;
  final String? photoUrl;
  final double rating;
  final String vehicleModel;
  final String plate;
  final String phone;

  /// Last reported position; the demo drives a static point.
  final double? lat;
  final double? lng;

  bool get hasPosition => lat != null && lng != null;

  String get vehicleLine {
    final List<String> parts = <String>[
      if (vehicleModel.isNotEmpty) vehicleModel,
      if (plate.isNotEmpty) plate,
    ];
    return parts.join(' • ');
  }
}

/// A shipment as the booking and tracking screens read it.
///
/// The transition timestamps live in [transitions] instead of seven nullable
/// fields, so the timeline is built by walking [ShipmentTimeline.forTier] and
/// the two tiers cannot drift apart.
@immutable
class Shipment {
  const Shipment({
    required this.id,
    this.status = ShipmentStatus.pending,
    this.tier = RideTier.intra,
    this.size = ShipmentSize.medium,
    this.from = RidePlace.none,
    this.to = RidePlace.none,
    this.stops = const <RidePlace>[],
    this.vehicleKey = '',
    this.vehicleLabel = '',
    this.paymentMethod = 'cash',
    this.price = 0,
    this.distanceKm = 0,
    this.declaredValue = 0,
    this.serviceFee = 0,
    this.addOnKeys = const <String>[],
    this.carrier,
    this.transitions = const <ShipmentStatus, DateTime>{},
    this.scheduledAt,
    this.createdAt,
    this.deliveredAt,
    this.proofPhotoUrl,
    this.proofSignatureUrl,
    this.notes = '',
    this.packageDescription = '',
    this.senderName = '',
    this.senderPhone = '',
    this.recipientName = '',
    this.recipientPhone = '',
    this.building = '',
    this.apartment = '',
    this.floor = '',
    this.deliveryNotes = '',
    this.carrierId = '',
    this.riderId = '',
    this.assignedAt,
    this.paymentStatus = ShipmentPaymentStatus.pending,
    this.paymentChannel,
    this.paymentDeadline,
    this.codAmount,
    this.platformFee,
    this.codCollectedAt,
  });

  final String id;
  final ShipmentStatus status;
  final RideTier tier;
  final ShipmentSize size;
  final RidePlace from;
  final RidePlace to;
  final List<RidePlace> stops;
  final String vehicleKey;
  final String vehicleLabel;
  final String paymentMethod;
  final double price;

  /// The road between the two doors, as the booking quoted it. Zero on a row
  /// booked before the field was written; the card says so rather than dividing
  /// the price by nothing.
  final double distanceKm;
  final double declaredValue;
  final double serviceFee;
  final List<String> addOnKeys;
  final ShipmentCarrier? carrier;

  /// When each reached step happened. Missing key = step not reached yet.
  final Map<ShipmentStatus, DateTime> transitions;

  final DateTime? scheduledAt;
  final DateTime? createdAt;
  final DateTime? deliveredAt;

  /// Proof of delivery, filled in the real backend after upload.
  final String? proofPhotoUrl;
  final String? proofSignatureUrl;
  final String notes;

  /// What the parcel is, in the sender's words. Empty on every row booked
  /// before the booking form started asking.
  final String packageDescription;

  /// تفاصيل المرسل والمستلم وعنوان التسليم (للكابتن).
  final String senderName;
  final String senderPhone;
  final String recipientName;
  final String recipientPhone;
  final String building;
  final String apartment;
  final String floor;
  final String deliveryNotes;

  /// The captain who won the auction, even before the carrier card resolves.
  final String carrierId;

  /// The sender who booked the parcel. The return flow is his to confirm, so the
  /// screen has to know whether the signed-in user is him.
  final String riderId;

  /// Auction / settlement state (0054).
  final DateTime? assignedAt;
  final ShipmentPaymentStatus paymentStatus;
  final ShipmentPaymentChannel? paymentChannel;
  final DateTime? paymentDeadline;
  final double? codAmount;
  final double? platformFee;
  final DateTime? codCollectedAt;

  /// True when the signed-in captain is the one holding this parcel.
  bool isCarriedBy(String? userId) => userId != null && carrierId == userId;

  /// True while the captain still owes the platform and the grace has not run out.
  bool get awaitsWalletPayment =>
      paymentStatus == ShipmentPaymentStatus.pending && paymentChannel == ShipmentPaymentChannel.wallet;

  /// True until the courier has the parcel in his hands: the auction step and
  /// the accepted step are both "not picked up yet".
  bool get awaitsPickup =>
      status == ShipmentStatus.pending || status == ShipmentStatus.assigned;

  /// True once he carries it and before it is delivered — the window in which
  /// "تم التسليم" / "تم التسليم واستلمت" is the next action.
  /// True while the parcel is on its way back to the sender: the courier's next
  /// action is the sender's confirmation, not a delivery.
  bool get isReturning => status == ShipmentStatus.returning;

  /// True once the courier has it in his hands and is working the parcel.
  bool get readyForHandover =>
      status == ShipmentStatus.pickedUp ||
      status == ShipmentStatus.inTransit ||
      status == ShipmentStatus.outForDelivery;

  /// The amount the recipient hands over on delivery.
  double get collectOnDelivery => codAmount ?? price;

  List<ShipmentStatus> get timeline => ShipmentTimeline.forTier(tier);

  int get stepIndex => ShipmentTimeline.indexOf(status, tier);

  DateTime? timeOf(ShipmentStatus step) => transitions[step];

  bool get isScheduled => scheduledAt != null;

  bool get hasProof => status == ShipmentStatus.delivered;

  /// Inter/travel freight is signed for; an intra parcel only gets a photo.
  bool get requiresSignature => hasProof && tier != RideTier.intra;

  bool get canCancel => status.canCancel;

  Shipment copyWith({
    ShipmentStatus? status,
    List<RidePlace>? stops,
    ShipmentCarrier? carrier,
    Map<ShipmentStatus, DateTime>? transitions,
    DateTime? deliveredAt,
    String? proofPhotoUrl,
    String? proofSignatureUrl,
    String? notes,
    String? senderName,
    String? senderPhone,
    String? recipientName,
    String? recipientPhone,
    String? building,
    String? apartment,
    String? floor,
    String? deliveryNotes,
    String? carrierId,
    Object? assignedAt = _sentinel,
    ShipmentPaymentStatus? paymentStatus,
    Object? paymentChannel = _sentinel,
    Object? paymentDeadline = _sentinel,
    Object? codAmount = _sentinel,
    Object? platformFee = _sentinel,
    Object? codCollectedAt = _sentinel,
  }) =>
      Shipment(
        id: id,
        status: status ?? this.status,
        tier: tier,
        size: size,
        from: from,
        to: to,
        stops: stops ?? this.stops,
        vehicleKey: vehicleKey,
        vehicleLabel: vehicleLabel,
        paymentMethod: paymentMethod,
        price: price,
        serviceFee: serviceFee,
        addOnKeys: addOnKeys,
        carrier: carrier ?? this.carrier,
        transitions: transitions ?? this.transitions,
        scheduledAt: scheduledAt,
        createdAt: createdAt,
        deliveredAt: deliveredAt ?? this.deliveredAt,
        proofPhotoUrl: proofPhotoUrl ?? this.proofPhotoUrl,
        proofSignatureUrl: proofSignatureUrl ?? this.proofSignatureUrl,
        notes: notes ?? this.notes,
        senderName: senderName ?? this.senderName,
        senderPhone: senderPhone ?? this.senderPhone,
        recipientName: recipientName ?? this.recipientName,
        recipientPhone: recipientPhone ?? this.recipientPhone,
        building: building ?? this.building,
        apartment: apartment ?? this.apartment,
        floor: floor ?? this.floor,
        deliveryNotes: deliveryNotes ?? this.deliveryNotes,
        carrierId: carrierId ?? this.carrierId,
        assignedAt: identical(assignedAt, _sentinel) ? this.assignedAt : assignedAt as DateTime?,
        paymentStatus: paymentStatus ?? this.paymentStatus,
        paymentChannel: identical(paymentChannel, _sentinel)
            ? this.paymentChannel
            : paymentChannel as ShipmentPaymentChannel?,
        paymentDeadline:
            identical(paymentDeadline, _sentinel) ? this.paymentDeadline : paymentDeadline as DateTime?,
        codAmount:
            identical(codAmount, _sentinel) ? this.codAmount : (codAmount as num?)?.toDouble(),
        platformFee:
            identical(platformFee, _sentinel) ? this.platformFee : (platformFee as num?)?.toDouble(),
        codCollectedAt:
            identical(codCollectedAt, _sentinel) ? this.codCollectedAt : codCollectedAt as DateTime?,
      );

  static const Object _sentinel = Object();
}


/// One entry of the return-reason list the admin owns. The `fault` is what the
/// database decides the money by: a reason outside the courier's control raises
/// an admin decision on the freight, his own fault raises nothing.
class ShipmentReturnReason {
  const ShipmentReturnReason({
    required this.code,
    required this.label,
    required this.fault,
  });

  final String code;
  final String label;

  /// `outside` or `courier`, straight from `shipment_return_reasons.fault`.
  final String fault;

  bool get isOutside => fault == 'outside';

  static ShipmentReturnReason fromMap(Map<String, dynamic> map) => ShipmentReturnReason(
        code: '${map['code']}',
        label: '${map['label_ar'] ?? map['code']}',
        fault: '${map['fault'] ?? 'courier'}',
      );
}
