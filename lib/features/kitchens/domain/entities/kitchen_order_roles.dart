import '../../../../core/utils/json_utils.dart';

/// One kitchen order, cut in two.
///
/// The cook and the captain are looking at the same order and neither needs the
/// same half of it. The cook needs what she has to put in a bag: the dishes, the
/// quantities, what each costs, what the customer asked for, and who is coming
/// to take it. The captain needs what he has to drive: where to collect, where
/// to deliver, who to ring at each end, and how much money changes hands.
///
/// The split is a rule, not a layout preference, so it lives in the models and
/// not only in the widgets:
///
///   * [KitchenHandover] is the cook's half. It can carry a captain's name and
///     number because she has to hand the food to him, and it has no field for
///     the customer's name, address or number — the captain delivers, so the
///     kitchen does not need them and a screen cannot print what the model
///     cannot hold.
///   * [KitchenDelivery] is the captain's half. It carries both addresses and
///     both numbers because he stands at both doors, and it carries no dish, no
///     quantity and no unit price — he collects a total, he does not read a
///     receipt.
///
/// Both are filled by a server function that checks who is asking (migration
/// 20270161): the cook's function answers only for her own kitchen, the
/// captain's only for a delivery assigned to him. Reading these off the order
/// row directly is not possible and must not be made possible: `kitchens.phone`
/// is outside every client role's grant, and `kitchen_orders` is not readable by
/// a captain at all.

/// Where the food is, as the cook can prove it.
///
/// Each value is a fact the database holds, not a sentence: `not_dispatched` is
/// a kitchen order with no request, `searching` is a request in the auction with
/// no trip, and the rest are the trip's own timestamps. A stage the app does not
/// know falls back to [notDispatched] and says so out loud in debug, because the
/// alternative — showing «لسه في المطبخ» for a delivery that has already left —
/// is the kind of quiet wrong answer that gets a second order cooked.
enum KitchenHandoverStage {
  notDispatched,
  searching,
  coming,
  atTheKitchen,
  onTheWay,
  delivered,
  cancelled;

  String get wire => switch (this) {
        KitchenHandoverStage.atTheKitchen => 'at_the_kitchen',
        KitchenHandoverStage.onTheWay => 'on_the_way',
        KitchenHandoverStage.notDispatched => 'not_dispatched',
        _ => name,
      };

  /// The `l10n` key for the one sentence this stage prints.
  String get labelKey => 'kitchenHandover_$wire';

  /// A captain has the order in hand — accepted it, or is at the door, or has
  /// already left with it. Only then is there a name and a number to show.
  bool get hasCaptain =>
      this == KitchenHandoverStage.coming ||
      this == KitchenHandoverStage.atTheKitchen ||
      this == KitchenHandoverStage.onTheWay ||
      this == KitchenHandoverStage.delivered;

  /// Nothing is going to change on this order any more.
  bool get isOver =>
      this == KitchenHandoverStage.delivered ||
      this == KitchenHandoverStage.cancelled;

  static KitchenHandoverStage parse(String raw) {
    for (final KitchenHandoverStage stage in KitchenHandoverStage.values) {
      if (stage.wire == raw || stage.name == raw) return stage;
    }
    recordUnknownValue(
        'KitchenHandoverStage', raw, KitchenHandoverStage.notDispatched.name);
    return KitchenHandoverStage.notDispatched;
  }
}

/// The cook's half of an order: who is coming, and when.
///
/// `null` where a screen would otherwise invent something. A captain who has not
/// given a number has none recorded, and the block says that instead of drawing
/// an empty row; an ETA that the trip does not know is absent rather than a
/// guessed ten minutes.
class KitchenHandover {
  const KitchenHandover({
    required this.stage,
    this.captainName,
    this.captainPhone,
    this.etaMinutes,
    this.assignedAt,
  });

  final KitchenHandoverStage stage;
  final String? captainName;
  final String? captainPhone;

  /// Minutes until he reaches her door, when the accepted offer carried an ETA.
  /// Null is "not known", never zero.
  final int? etaMinutes;
  final DateTime? assignedAt;

  /// Trimmed, and empty is null: a name of spaces is a name the screen would
  /// draw as a gap with a heading over it.
  String? get name {
    final String? value = captainName?.trim();
    return value == null || value.isEmpty ? null : value;
  }

  String? get phone {
    final String? value = captainPhone?.trim();
    return value == null || value.isEmpty ? null : value;
  }

  factory KitchenHandover.fromMap(Map<String, dynamic> map) => KitchenHandover(
        stage: KitchenHandoverStage.parse(Json.str(map['stage'])),
        captainName: Json.strOrNull(map['captain_name']),
        captainPhone: Json.strOrNull(map['captain_phone']),
        etaMinutes: map['eta_minutes'] == null
            ? null
            : Json.integer(map['eta_minutes']),
        assignedAt: Json.dateOrNull(map['assigned_at']),
      );
}

/// Where the food is, from the captain's side.
enum KitchenDeliveryStage {
  toKitchen,
  atKitchen,
  toCustomer,
  delivered,
  cancelled;

  String get wire => switch (this) {
        KitchenDeliveryStage.toKitchen => 'to_kitchen',
        KitchenDeliveryStage.atKitchen => 'at_kitchen',
        KitchenDeliveryStage.toCustomer => 'to_customer',
        _ => name,
      };

  String get labelKey => 'kitchenDeliveryStage_$wire';

  static KitchenDeliveryStage parse(String raw) {
    for (final KitchenDeliveryStage stage in KitchenDeliveryStage.values) {
      if (stage.wire == raw || stage.name == raw) return stage;
    }
    recordUnknownValue(
        'KitchenDeliveryStage', raw, KitchenDeliveryStage.toKitchen.name);
    return KitchenDeliveryStage.toKitchen;
  }
}

/// The captain's half of a kitchen order: two doors and the money.
///
/// The two addresses are written the way the people at those doors wrote them,
/// because that is the only version that gets a driver to the right building in
/// a city where the landmark is the address. The two numbers are the ones to
/// ring at each end.
class KitchenDelivery {
  const KitchenDelivery({
    required this.orderId,
    required this.requestId,
    required this.kitchenName,
    required this.pickupAddress,
    required this.dropAddress,
    required this.collectTotal,
    required this.deliveryFee,
    required this.paymentMethod,
    required this.stage,
    this.kitchenPhone,
    this.customerName,
    this.customerPhone,
  });

  final String orderId;
  final String requestId;
  final String kitchenName;

  /// Street, building and the landmark the cook wrote when she applied.
  final String pickupAddress;
  final String dropAddress;
  final String? kitchenPhone;
  final String? customerName;
  final String? customerPhone;

  /// What the whole order was worth — `kitchen_orders.total`, the same number
  /// the cook's receipt ends on.
  ///
  /// **This is not what the captain collects.** Since `20270216` a kitchen order
  /// can be part paid up front (a deposit) and the rest is collected at the
  /// door, so `total` and "money in his hand" are different numbers and only
  /// `due_amount` is the second one. `KitchenDeliveryDue` is that read. Printing
  /// this total as the amount to collect told a captain to ask a customer for
  /// money she had already paid, and told him to ask for nothing when half was
  /// still owed.
  final double collectTotal;

  /// The kitchen's delivery fee — the captain's fare for this run, before the
  /// platform's commission.
  final double deliveryFee;
  final String paymentMethod;
  final KitchenDeliveryStage stage;

  /// True when the order was paid by a method other than cash. It says the
  /// method, not that nothing is owed: a wallet order with a deposit still owes
  /// the rest at the door, and only [KitchenDeliveryDue.dueAmount] knows how
  /// much.
  bool get paidUpfront => paymentMethod.trim().toLowerCase() != 'cash';

  String? get kitchenNumber => _trimmed(kitchenPhone);
  String? get customer => _trimmed(customerName);
  String? get customerNumber => _trimmed(customerPhone);
  String? get pickup => _trimmed(pickupAddress);
  String? get drop => _trimmed(dropAddress);

  static String? _trimmed(String? value) {
    final String text = (value ?? '').trim();
    return text.isEmpty ? null : text;
  }

  factory KitchenDelivery.fromMap(Map<String, dynamic> map) => KitchenDelivery(
        orderId: Json.str(map['order_id']),
        requestId: Json.str(map['request_id']),
        kitchenName: Json.str(map['kitchen_name']),
        pickupAddress: Json.str(map['pickup_address']),
        dropAddress: Json.str(map['drop_address']),
        kitchenPhone: Json.strOrNull(map['kitchen_phone']),
        customerName: Json.strOrNull(map['customer_name']),
        customerPhone: Json.strOrNull(map['customer_phone']),
        collectTotal: Json.dbl(map['total']),
        deliveryFee: Json.dbl(map['delivery_fee']),
        paymentMethod: Json.str(map['payment_method'], 'cash'),
        stage: KitchenDeliveryStage.parse(Json.str(map['stage'])),
      );
}

/// What the captain actually collects: `kitchen_delivery_due(p_request_id)`.
///
/// The database wrote this function for this screen and nothing called it, so
/// the screen printed `total` as the amount to collect. On a part-paid order
/// that number is not money in his hand — it is the price of the food — and the
/// captain either asks for money already paid or asks for nothing while half is
/// still owed.
///
/// A null here means the amount could not be read (not his delivery, no order,
/// a failed call). The screen says so and shows no amount: falling back to
/// `total` is the bug this read exists to fix.
class KitchenDeliveryDue {
  const KitchenDeliveryDue({
    required this.total,
    required this.paidAmount,
    required this.dueAmount,
    required this.dueMethod,
    this.reference,
    this.placedAt,
  });

  /// `K-0008` — the number everyone on this order can say out loud. Null when
  /// the order predates the column, and the screen prints the kitchen and the
  /// day instead of a fragment of a uuid.
  final String? reference;

  /// When the order was placed, for that fallback.
  final DateTime? placedAt;

  /// The order's whole value, for context only.
  final double total;

  /// Taken before the delivery — a deposit, or the whole order.
  final double paidAmount;

  /// The money in his hand. Never `total`.
  final double dueAmount;

  /// How the due is collected: 'cash' at the door, or empty when nothing is due.
  final String dueMethod;

  bool get isFullyPaid => dueAmount <= 0.005;
  bool get isPartPaid => paidAmount > 0.005 && dueAmount > 0.005;

  /// Null when the server refused or failed: an error object is not a zero.
  static KitchenDeliveryDue? fromMap(Map<String, dynamic> map) {
    if (map['error'] != null) return null;
    if (map['due_amount'] == null) return null;
    return KitchenDeliveryDue(
      total: Json.dbl(map['total']),
      paidAmount: Json.dbl(map['paid_amount']),
      dueAmount: Json.dbl(map['due_amount']),
      dueMethod: Json.str(map['due_method']),
      reference: Json.strOrNull(map['reference']),
      placedAt: Json.dateOrNull(map['created_at']),
    );
  }
}
