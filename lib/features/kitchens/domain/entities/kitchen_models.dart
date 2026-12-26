import '../../../../core/utils/json_utils.dart';
import '../../../../core/utils/formatters.dart';

/// One kitchen as a customer is allowed to see it.
///
/// Mirrors the `kitchen_cards` view (migration 20270107), not the `kitchens`
/// table: the view is the only projection a customer can read, and it leaves
/// out the phone, the commission and the cook's address on purpose. There is
/// deliberately no `streetAddress` field on this class — a screen cannot show
/// what the model cannot hold.
class Kitchen {
  const Kitchen({
    required this.id,
    required this.name,
    required this.area,
    this.city = '',
    this.description = '',
    this.coverUrl,
    this.cookPortraitUrl,
    this.photoUrls = const <String>[],
    this.isOpen = true,
    this.minOrder = 0,
    this.deliveryFee = 0,
    this.serviceFee = 0,
    this.prepMinutes = 0,
    this.sortOrder = 0,
    this.createdAt,
    this.opensAtLocal,
    this.closesAtLocal,
    this.todayLocal,
  });

  final String id;
  final String name;

  /// The neighbourhood only («فيصل», «الهرم»). Never finer than this.
  final String area;
  final String city;
  final String description;
  final String? coverUrl;

  /// Her own photograph. The kitchen page shows it where the cover sits: a woman
  /// cooking for her neighbours is the reason anyone orders, and a dish photo
  /// cannot carry that. Null means she has not sent one, and the page falls back
  /// to the cover rather than showing a hole.
  final String? cookPortraitUrl;
  final List<String> photoUrls;
  final bool isOpen;
  final double minOrder;
  final double deliveryFee;

  /// The platform's cut, a column on the kitchen row that
  /// `place_kitchen_order` adds to every order. It was missing from this entity,
  /// so the client could not print it and the total looked 3 ج.م too high.
  final double serviceFee;
  final int prepMinutes;
  final int sortOrder;
  final DateTime? createdAt;

  /// When she opens next, and when she shuts, as **Cairo wall-clock with no
  /// zone** — the database converts and the client only formats, because a
  /// kitchen's hours belong to the kitchen and not to the phone reading them. A
  /// customer in Dubai must see eleven at night in فيصل.
  final DateTime? opensAtLocal;
  final DateTime? closesAtLocal;

  /// Today in the kitchen's own clock. The label compares this against the two
  /// above to say «النهارده» or «بكرة», so it never guesses today from the
  /// device.
  final DateTime? todayLocal;

  /// A kitchen the operator paused, or one that closed for the night, still
  /// appears in the list — it is simply not orderable. Hiding it would make a
  /// favourite vanish without explanation.
  bool get orderable => isOpen;

  /// The same kitchen with one field changed. Used by the demo repository when
  /// the cook flips today's switch; the backend re-reads the row instead.
  Kitchen copyWith({bool? isOpen}) => Kitchen(
        id: id,
        name: name,
        area: area,
        city: city,
        description: description,
        coverUrl: coverUrl,
        cookPortraitUrl: cookPortraitUrl,
        photoUrls: photoUrls,
        isOpen: isOpen ?? this.isOpen,
        minOrder: minOrder,
        deliveryFee: deliveryFee,
        serviceFee: serviceFee,
        prepMinutes: prepMinutes,
        sortOrder: sortOrder,
        createdAt: createdAt,
      );

  factory Kitchen.fromMap(Map<String, dynamic> map) => Kitchen(
        id: Json.str(map['id']),
        name: Json.str(map['name']),
        area: Json.str(map['area']),
        city: Json.str(map['city']),
        description: Json.str(map['description']),
        coverUrl: Json.strOrNull(map['cover_url']),
        cookPortraitUrl: Json.strOrNull(map['cook_portrait_url']),
        photoUrls: Json.strings(map['photo_urls']),
        isOpen: Json.boolean(map['is_open'], true),
        minOrder: Json.dbl(map['min_order']),
        deliveryFee: Json.dbl(map['delivery_fee']),
        serviceFee: Json.dbl(map['service_fee']),
        prepMinutes: Json.integer(map['prep_minutes']),
        sortOrder: Json.integer(map['sort_order']),
        createdAt: Json.dateOrNull(map['created_at']),
        opensAtLocal: Json.dateOrNull(map['opens_next_at_local']),
        closesAtLocal: Json.dateOrNull(map['closes_next_at_local']),
        todayLocal: Json.dateOrNull(map['today_local']),
      );
}

/// One day of a kitchen's week: when she opens, when she shuts.
///
/// Minutes after midnight rather than a `TimeOfDay`, because this is what the
/// database stores (`time`) and what the overnight rule is written in: a close
/// at or before the open is a window that crosses midnight, which for food is
/// normal — a kitchen serving dinner shuts at two in the morning. The form must
/// accept that, not refuse it.
///
/// `weekday` is Postgres' `extract(dow)`: 0 is Sunday, 6 is Saturday. It is not
/// shifted here, because a second numbering would be a second thing to get
/// wrong on the one day it matters.
class KitchenHours {
  const KitchenHours({
    required this.weekday,
    required this.opensMinutes,
    required this.closesMinutes,
  });

  final int weekday;
  final int opensMinutes;
  final int closesMinutes;

  /// A window that ends at or before it starts is one that runs past midnight.
  bool get isOvernight => closesMinutes <= opensMinutes;

  /// `HH:MM` as Postgres reads a `time`, so the round trip never carries a
  /// locale or a zone.
  static String hhmm(int minutes) {
    final int m = minutes.clamp(0, 24 * 60 - 1);
    final String h = (m ~/ 60).toString().padLeft(2, '0');
    final String mm = (m % 60).toString().padLeft(2, '0');
    return '$h:$mm';
  }

  String get opensHhmm => hhmm(opensMinutes);
  String get closesHhmm => hhmm(closesMinutes);

  Map<String, dynamic> toRow() => <String, dynamic>{
        'weekday': weekday,
        'opens_at': opensHhmm,
        'closes_at': closesHhmm,
      };

  /// Tolerant: a row the database cannot have written is dropped by the caller
  /// rather than guessed at, because a guessed hour is a customer at a shut door.
  static KitchenHours? fromRow(Map<String, dynamic> row) {
    final Object? rawDay = row['weekday'];
    final int? day = rawDay is num ? rawDay.toInt() : int.tryParse('$rawDay');
    final int? opens = _minutes(row['opens_at']);
    final int? closes = _minutes(row['closes_at']);
    if (day == null || day < 0 || day > 6 || opens == null || closes == null) {
      return null;
    }
    return KitchenHours(
        weekday: day, opensMinutes: opens, closesMinutes: closes);
  }

  /// `HH:MM[:SS]` to minutes after midnight. Null for anything else.
  static int? _minutes(Object? value) {
    if (value is! String) return null;
    final List<String> parts = value.split(':');
    if (parts.length < 2) return null;
    final int? h = int.tryParse(parts[0]);
    final int? m = int.tryParse(parts[1]);
    if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) {
      return null;
    }
    return h * 60 + m;
  }

  KitchenHours copyWith({int? opensMinutes, int? closesMinutes}) =>
      KitchenHours(
        weekday: weekday,
        opensMinutes: opensMinutes ?? this.opensMinutes,
        closesMinutes: closesMinutes ?? this.closesMinutes,
      );
}

/// One dish on a kitchen's menu. `available` is the operator's switch: an
/// unavailable dish stays visible and priced but cannot be added, which is what
/// a customer needs to see at 9pm when the cook has run out.
/// What the public rating says about a kitchen.
///
/// Two numbers and nothing else: `kitchen_rating(uuid)` is a security-definer
/// function granted to anon, and it deliberately returns no rater, no comment
/// and no order. The table behind it is not readable from the app at all.
class KitchenRating {
  const KitchenRating({required this.count, this.avgStars});

  static const KitchenRating empty = KitchenRating(count: 0);

  final int count;

  /// Null when nothing has been rated. A zero would print «0.0 من ٥», which
  /// reads as a terrible kitchen rather than an unrated one.
  final double? avgStars;

  bool get hasRatings => count > 0 && avgStars != null;

  factory KitchenRating.fromMap(Map<String, dynamic> map) {
    final int count = Json.integer(map['ratings_count']);
    final double? avg =
        map['avg_stars'] == null ? null : Json.dbl(map['avg_stars']);
    return KitchenRating(count: count, avgStars: count > 0 ? avg : null);
  }
}

class KitchenDish {
  const KitchenDish({
    required this.id,
    required this.kitchenId,
    required this.name,
    required this.price,
    this.description,
    this.section = '',
    this.unit = '',
    this.parentId,
    this.photoUrl,
    this.available = true,
    this.sortOrder = 0,
    this.isToday = false,
    this.prepMinutes,
  });

  final String id;
  final String kitchenId;
  final String name;
  final String? description;

  /// The grouping on the kitchen page. Empty means the default section.
  final String section;

  /// How this price is sold: «كيلو», «نص كيلو». From the admin's `dish_units`
  /// list, never free text. Empty when the row predates the unit column.
  final String unit;

  /// The head dish this row is one unit of, or null when it stands alone.
  ///
  /// A dish sold in three units is three rows — each with its own unit and its
  /// own price — and every one of them is a real dish, so the order function
  /// keeps re-pricing from `kitchen_dishes` exactly as it does today.
  final String? parentId;

  final double price;
  final String? photoUrl;
  final bool available;
  final int sortOrder;

  /// She cooked it today (20270216). Separate from [available]: a dish can be on
  /// the menu and not cooked today, or cooked today and sold out by noon. The
  /// customer's browse reads it from `kitchen_dish_today`, because production's
  /// menu view is not rebuilt to carry it.
  final bool isToday;

  /// How long this dish takes to make, in minutes.
  ///
  /// **Null when nobody set it, never 0.** An order's preparation time is the
  /// longest of its dishes; a missing time read as zero would pull the estimate
  /// down to a promise the kitchen cannot keep, so it stays null and the order's
  /// estimate stays unknown until the cook fills it in.
  final int? prepMinutes;

  /// The name with its unit, for the cart, the order and the captain's card: a
  /// cook must never be handed «ملوخية» and have to guess which weight it is.
  String get displayName =>
      unit.trim().isEmpty ? name : '$name — ${unit.trim()}';

  bool get isUnit => parentId != null;

  factory KitchenDish.fromMap(Map<String, dynamic> map) => KitchenDish(
        id: Json.str(map['id']),
        kitchenId: Json.str(map['kitchen_id']),
        name: Json.str(map['name']),
        description: Json.strOrNull(map['description']),
        section: Json.str(map['section']),
        unit: Json.str(map['unit']),
        parentId: Json.strOrNull(map['parent_id']),
        price: Json.dbl(map['price']),
        photoUrl: Json.strOrNull(map['photo_url']),
        available: Json.boolean(map['available'], true),
        sortOrder: Json.integer(map['sort_order']),
        isToday: Json.boolean(map['is_today']),
        prepMinutes: Json.integerOrNull(map['prep_minutes']),
      );

  /// Stored inside `kitchen_orders.items` and inside the cart snapshot.
  Map<String, dynamic> toMap() => <String, dynamic>{
        'dish_id': id,
        'kitchen_id': kitchenId,
        'name': name,
        'unit': unit,
        'price': price,
        'photo_url': photoUrl,
      };
}

/// The rows a customer sees as dishes.
///
/// How long an order takes, from the dishes in it.
///
/// The owner's rule, in his own example: two dishes of 40 and 50 minutes make an
/// order of **50**, not 90 and not 45 — «اذن مدة تحضير الاوردر ٥٠ دقيقة». The
/// kitchen works on the dishes at the same time, so the slowest one is what the
/// customer waits for.
///
/// **Null when any dish has no time set.** Not zero, and not the maximum of the
/// ones that do: an order with one unknown dish has an unknown estimate, and
/// showing 40 for it would be a promise nobody made.
///
/// This is a function and not a column on purpose. A stored copy would be a
/// second editable duration, and changing one dish tomorrow would leave every
/// open order's copy saying yesterday's number.
int? orderPrepMinutes(Iterable<int?> dishMinutes) {
  int? slowest;
  bool any = false;
  for (final int? minutes in dishMinutes) {
    any = true;
    if (minutes == null || minutes <= 0) return null;
    if (slowest == null || minutes > slowest) slowest = minutes;
  }
  return any ? slowest : null;
}

/// A unit row belongs to its head dish and is never listed beside it: two tiles
/// called «ملوخية» with different weights is the same dish twice, not a choice.
List<KitchenDish> headDishes(List<KitchenDish> all) => all
    .where((KitchenDish dish) => dish.parentId == null)
    .toList(growable: false);

/// The units of one dish, the head first and then the rest in menu order.
///
/// The head is always in the list because it is the default unit — the one the
/// control outside the dish page adds — so a dish with no children answers with
/// itself and the dish page draws exactly as it did before.
List<KitchenDish> dishUnits(List<KitchenDish> all, KitchenDish head) =>
    <KitchenDish>[
      head,
      ...all.where((KitchenDish dish) => dish.parentId == head.id),
    ];

/// The cheapest price a dish can be bought at, which is what the card shows when
/// a dish has units: «من ٣٥» is honest, the head's price would hide the choice.
double lowestPrice(List<KitchenDish> units) =>
    units.where((KitchenDish unit) => unit.available).fold<double>(
        double.infinity,
        (double low, KitchenDish unit) => unit.price < low ? unit.price : low);

enum KitchenOrderStatus {
  pending,
  accepted,
  preparing,
  dispatching,
  dispatchStalled,
  onTheWay,
  delivered,
  cancelled,
  rejected,
}

extension KitchenOrderStatusX on KitchenOrderStatus {
  /// An order that will not move again: the state in which a problem can still
  /// be reported and the money is still worth holding.
  bool get isClosed =>
      this == KitchenOrderStatus.cancelled ||
      this == KitchenOrderStatus.rejected ||
      this == KitchenOrderStatus.delivered;

  /// The value stored in `kitchen_orders.status`.
  String get wire => switch (this) {
        KitchenOrderStatus.onTheWay => 'on_the_way',
        KitchenOrderStatus.dispatchStalled => 'dispatch_stalled',
        _ => name,
      };

  /// The `l10n` key for this state, resolved by the screen that shows it.
  String get labelKey => 'kitchenOrderStatus_$wire';

  /// States a customer can still cancel from (item 86). The server decides
  /// what cancelling costs; this only says whether the button is offered.
  bool get customerCanCancel =>
      this == KitchenOrderStatus.pending ||
      this == KitchenOrderStatus.accepted ||
      this == KitchenOrderStatus.preparing ||
      this == KitchenOrderStatus.dispatching ||
      this == KitchenOrderStatus.dispatchStalled;

  /// States where the kitchen has nothing left to do: the order is with the
  /// captain, or finished, or gone. Her screen shows these without buttons.
  bool get isSettled =>
      this == KitchenOrderStatus.onTheWay ||
      this == KitchenOrderStatus.delivered ||
      this == KitchenOrderStatus.cancelled ||
      this == KitchenOrderStatus.rejected;
}

KitchenOrderStatus kitchenOrderStatusFrom(String raw) {
  for (final KitchenOrderStatus status in KitchenOrderStatus.values) {
    if (status.wire == raw || status.name == raw) return status;
  }
  // A status the app does not know is a real state in the database, so falling
  // back to `pending` would show a delivered order as if it still needed
  // accepting. Debug builds say so out loud instead of guessing silently.
  recordUnknownValue(
      'KitchenOrderStatus', raw, KitchenOrderStatus.pending.name);
  return KitchenOrderStatus.pending;
}

/// Her own kitchen, as `my_kitchens()` returns it.
///
/// It carries the area and never the street: the pickup point lives in
/// `kitchen_pickup`, which has no policy for a cook, and this model has no field
/// for it, so no screen can leak what the database will not hand over.
class CookKitchen {
  const CookKitchen({
    required this.id,
    required this.name,
    this.area = '',
    this.isOpen = true,
    this.memberRole = 'cook',
    this.cookPortraitUrl,
  });

  final String id;
  final String name;
  final String area;
  final bool isOpen;
  final String memberRole;

  /// Her own portrait (`kitchens.cook_portrait_url`), the photo she uploads on
  /// «بيانات المطبخ» under «صورتك». Null when she has not uploaded one — the
  /// drawer draws her initial then, never a generic avatar.
  final String? cookPortraitUrl;

  factory CookKitchen.fromMap(Map<String, dynamic> map) => CookKitchen(
        id: Json.str(map['kitchen_id']),
        name: Json.str(map['name']),
        area: Json.str(map['area']),
        isOpen: Json.boolean(map['is_open']),
        memberRole: Json.str(map['member_role'], 'cook'),
        // The repository already selects `cook_portrait_url` on every kitchen
        // read; this model was the layer that dropped it.
        cookPortraitUrl: Json.strOrNull(map['cook_portrait_url']),
      );

  CookKitchen copyWith({bool? isOpen}) => CookKitchen(
        id: id,
        name: name,
        area: area,
        isOpen: isOpen ?? this.isOpen,
        memberRole: memberRole,
        cookPortraitUrl: cookPortraitUrl,
      );
}

/// A line as stored in `kitchen_orders.items`: a snapshot, so an edited price
/// never rewrites what a customer already paid.
class KitchenOrderItem {
  const KitchenOrderItem({
    required this.dishId,
    required this.name,
    required this.qty,
    required this.unitPrice,
    this.unit = '',
  });

  final String dishId;
  final String name;
  final int qty;
  final double unitPrice;

  /// The unit this line was sold by — «نص كيلو». Snapshotted with the name, so
  /// a cook reading an old order sees what was bought even after the dish is
  /// renamed or the unit retired.
  final String unit;

  double get total => unitPrice * qty;

  /// What every screen prints: the dish and the unit it was bought in. A cook
  /// must never be handed «ملوخية» and have to guess the weight.
  String get displayName =>
      unit.trim().isEmpty ? name : '$name — ${unit.trim()}';

  factory KitchenOrderItem.fromMap(Map<String, dynamic> map) =>
      KitchenOrderItem(
        dishId: Json.str(map['dish_id']),
        name: Json.str(map['name']),
        unit: Json.str(map['unit']),
        qty: Json.integer(map['qty'], 1),
        unitPrice: Json.dbl(map['price'], Json.dbl(map['unit_price'])),
      );

  Map<String, dynamic> toMap() => <String, dynamic>{
        'dish_id': dishId,
        'name': name,
        'unit': unit,
        'qty': qty,
        'price': unitPrice,
      };
}

/// The delivery address chosen at checkout, the same JSONB shape the grocery
/// checkout writes into `grocery_orders.address`.
class KitchenAddress {
  const KitchenAddress({
    required this.id,
    required this.label,
    required this.details,
    this.isDefault = false,
    this.phone = '',
    this.lat,
    this.lng,
  });

  final String id;
  final String label;

  /// The written address — building, floor, apartment and the landmark, never a
  /// coordinate. A home kitchen is found by the landmark, not by a postcode.
  final String details;
  final bool isDefault;

  /// The number the driver calls for this order.
  final String phone;

  /// The map pin, when the rider dropped one on the address.
  final double? lat;
  final double? lng;

  KitchenAddress copyWith({String? label, String? details, String? phone}) =>
      KitchenAddress(
        id: id,
        label: label ?? this.label,
        details: details ?? this.details,
        isDefault: isDefault,
        phone: phone ?? this.phone,
        lat: lat,
        lng: lng,
      );

  factory KitchenAddress.fromMap(Map<String, dynamic> map) => KitchenAddress(
        id: Json.str(map['id']),
        label: Json.str(map['label']),
        details: Json.str(map['details']),
        isDefault: Json.boolean(map['is_default']),
        phone: Json.str(map['phone']),
        lat: map['lat'] is num ? (map['lat'] as num).toDouble() : null,
        lng: map['lng'] is num ? (map['lng'] as num).toDouble() : null,
      );

  Map<String, dynamic> toMap() => <String, dynamic>{
        'id': id,
        'label': label,
        'details': details,
        'is_default': isDefault,
        'phone': phone,
        if (lat != null) 'lat': lat,
        if (lng != null) 'lng': lng,
      };
}

/// Everything the checkout screen hands to the repository.
class KitchenOrderDraft {
  const KitchenOrderDraft({
    required this.kitchenId,
    required this.items,
    required this.address,
    required this.paymentMethod,
    this.couponCode,
    this.idempotencyKey,
    this.slotLabel,
    this.notes,
  });

  final String kitchenId;
  final List<KitchenOrderItem> items;
  final KitchenAddress address;
  final String paymentMethod;
  final String? couponCode;
  final String? idempotencyKey;
  final String? slotLabel;
  final String? notes;

  double get subtotal => items.fold<double>(
      0, (double sum, KitchenOrderItem item) => sum + item.total);

  List<Map<String, dynamic>> get itemParams =>
      items.map((KitchenOrderItem item) => item.toMap()).toList();
}

class KitchenOrder {
  const KitchenOrder({
    required this.id,
    required this.userId,
    required this.kitchenId,
    required this.status,
    required this.total,
    required this.items,
    required this.address,
    required this.paymentMethod,
    this.subtotal = 0,
    this.deliveryFee = 0,
    this.serviceFee = 0,
    this.discount = 0,
    this.createdAt,
    this.slotLabel,
    this.notes,
    this.customerName,
    this.reference,
    this.paidAmount,
    this.dueAmount,
    this.depositStatus = 'none',
    this.depositProofUrl,
    this.cancelReason,
    this.faultCause,
    this.faultHeld = false,
    this.faultRefunded = 0,
    this.faultChargedParty,
    this.faultChargedAmount = 0,
  });

  /// Why the order closed, exactly as the settlement wrote it: `fault_courier`,
  /// `fault_kitchen`, `fault_customer`, `fault_none`, or one of the older
  /// reasons. The card reads this, never its own guess.
  final String? cancelReason;

  /// Who the admin named. Null while the money is still held, because nobody
  /// has named anyone yet.
  final String? faultCause;

  /// True while the money is stopped and the order is waiting for a ruling.
  final bool faultHeld;

  /// What came back to the customer, and what the named party was charged.
  /// Both come from the same row as [faultCause], so the sentence and the
  /// number cannot disagree.
  final double faultRefunded;
  final String? faultChargedParty;
  final double faultChargedAmount;

  /// Whether the prepaid part has arrived: `none`, `paid` or `claimed`.
  ///
  /// Only `paid` is money. A transfer the customer says they made is
  /// `claimed` until an admin looks at the screenshot and confirms it — the
  /// owner's rule, and the reason this is a column and not a flag on
  /// `paymentMethod`.
  /// What was paid online and what is still owed at the door, frozen with the
  /// order (20270216). Null on a row placed before the split existed: the
  /// receipt says «غير معروف» rather than guessing.
  final double? paidAmount;
  final double? dueAmount;

  final String depositStatus;

  /// The screenshot the customer attached for a transfer, when there is one.
  /// A path in the private `payment-proofs` bucket, not a public URL.
  final String? depositProofUrl;

  /// A transfer whose deposit has not been confirmed yet: the state that shows
  /// the upload card and the «مش مدفوع غير لما يتأكد» sentence.
  bool get depositAwaitingConfirmation =>
      depositStatus == 'claimed' && paymentMethod == 'instapay';

  /// The number a customer, a cook and a captain all say out loud: `K-0008`.
  /// Null on an order written before the column existed, and the screens say so
  /// rather than inventing one from the id.
  final String? reference;

  final String id;
  final String userId;
  final String kitchenId;
  final KitchenOrderStatus status;

  /// Who ordered, frozen at the moment the order was placed.
  ///
  /// Nullable on purpose: `customer_name` arrived after the table did, so the
  /// orders already in it carry no name and none is invented for them. Null
  /// means "this order has no name", and the sheet says that by showing the
  /// address alone rather than a placeholder.
  final String? customerName;

  /// The receipt the server computed. The client's own arithmetic never
  /// overwrites these four numbers.
  final double subtotal;
  final double deliveryFee;
  final double serviceFee;
  final double discount;
  final double total;
  final List<KitchenOrderItem> items;
  final KitchenAddress address;
  final String paymentMethod;
  final DateTime? createdAt;
  final String? slotLabel;
  final String? notes;

  /// The same order in another state. Used by the demo repository, which has no
  /// backend to re-read the row from.
  KitchenOrder copyWithStatus(KitchenOrderStatus status) => KitchenOrder(
        id: id,
        userId: userId,
        kitchenId: kitchenId,
        status: status,
        subtotal: subtotal,
        deliveryFee: deliveryFee,
        serviceFee: serviceFee,
        discount: discount,
        total: total,
        items: items,
        address: address,
        paymentMethod: paymentMethod,
        createdAt: createdAt,
        slotLabel: slotLabel,
        notes: notes,
        customerName: customerName,
        reference: reference,
      );

  factory KitchenOrder.fromMap(Map<String, dynamic> map) => KitchenOrder(
        id: Json.str(map['id']),
        userId: Json.str(map['user_id']),
        kitchenId: Json.str(map['kitchen_id']),
        status: kitchenOrderStatusFrom(Json.str(map['status'])),
        subtotal: Json.dbl(map['subtotal']),
        deliveryFee: Json.dbl(map['delivery_fee']),
        serviceFee: Json.dbl(map['service_fee']),
        discount: Json.dbl(map['discount']),
        total: Json.dbl(map['total']),
        items: Json.maps(map['items']).map(KitchenOrderItem.fromMap).toList(),
        address: KitchenAddress.fromMap(Json.map(map['address'])),
        paymentMethod: Json.str(map['payment_method'], 'cash'),
        createdAt: Json.dateOrNull(map['created_at']),
        slotLabel: Json.strOrNull(map['slot_label']),
        notes: Json.strOrNull(map['notes']),
        customerName: Json.strOrNull(map['customer_name']),
        reference: Json.strOrNull(map['reference']),
        paidAmount: map['paid_amount'] == null ? null : Json.dbl(map['paid_amount']),
        dueAmount: map['due_amount'] == null ? null : Json.dbl(map['due_amount']),
        depositStatus: Json.str(map['deposit_status'], 'none'),
        depositProofUrl: Json.strOrNull(map['deposit_proof_url']),
        cancelReason: Json.strOrNull(map['cancel_reason']),
        faultCause: Json.strOrNull(_fault(map)?['cause']),
        faultHeld: Json.str(_fault(map)?['status'] ?? '', '') == 'held',
        faultRefunded: Json.dbl(_fault(map)?['refunded_to_customer']),
        faultChargedParty: Json.strOrNull(_fault(map)?['charged_party']),
        faultChargedAmount: Json.dbl(_fault(map)?['charged_amount']),
      );

  /// The fault row, when the query embedded it. PostgREST returns it as a map
  /// for a one-to-one embed and as a list when it cannot tell — both shapes are
  /// read here so one of them cannot silently drop the cause.
  static Map<String, dynamic>? _fault(Map<String, dynamic> map) {
    final dynamic raw = map['kitchen_order_faults'];
    if (raw is Map) return Map<String, dynamic>.from(raw);
    if (raw is List && raw.isNotEmpty && raw.first is Map) {
      return Map<String, dynamic>.from(raw.first as Map);
    }
    return null;
  }
}

/// The money block shared by the kitchen cart and the kitchen checkout.
///
/// The kitchen's own delivery and service fees come from the database row, so
/// two kitchens can charge differently without a release. [total] is what the
/// screen shows before submitting; the server recomputes it and its answer wins.
class KitchenTotals {
  const KitchenTotals({
    required this.subtotal,
    this.deliveryFee = 0,
    this.serviceFee = 0,
    this.discount = 0,
    this.minOrder = 0,
  });

  final double subtotal;
  final double deliveryFee;
  final double serviceFee;
  final double discount;
  final double minOrder;

  bool get isEmpty => subtotal <= 0;

  double get payableSubtotal =>
      (subtotal - discount).clamp(0, subtotal).toDouble();

  /// An empty cart pays nothing: no delivery and no service fee until there is
  /// something to deliver.
  double get total => isEmpty ? 0 : payableSubtotal + deliveryFee + serviceFee;

  bool get meetsMinimum => subtotal >= minOrder;

  double get missingForMinimum => meetsMinimum ? 0 : minOrder - subtotal;

  /// The three lines are the kitchen's own: `place_kitchen_order` charges
  /// subtotal + delivery_fee + service_fee - discount, so a total computed here
  /// without the service fee is 3 ج.م lighter than the order it becomes — which
  /// is exactly the defect a cook saw at checkout: lines of 50 and 15 under a
  /// total of 68.
  factory KitchenTotals.of(Kitchen kitchen, double subtotal,
          {double discount = 0}) =>
      KitchenTotals(
        subtotal: subtotal,
        deliveryFee: kitchen.deliveryFee,
        serviceFee: kitchen.serviceFee,
        discount: discount.clamp(0, subtotal).toDouble(),
        minOrder: kitchen.minOrder,
      );
}

/// What the cook's application form collects. Validated on the device for the
/// obvious mistakes and again inside `submit_kitchen_application` for the ones
/// that matter (phone shape, a duplicate still waiting for review).
class KitchenApplicationDraft {
  const KitchenApplicationDraft({
    required this.fullName,
    required this.phone,
    required this.area,
    required this.cooks,
    this.photoUrls = const <String>[],
    this.cookPortraitUrl,
    this.city = '',
    this.streetAddress = '',
    this.lat,
    this.lng,
  });

  final String fullName;
  final String phone;
  final String area;
  final String cooks;
  final List<String> photoUrls;

  /// The photograph of her, separate from the photos of her food: it is the one
  /// that ends up where the cover sits on her page. Optional — a woman who does
  /// not want her face on the internet can send her food and still open a
  /// kitchen, and the page falls back to the cover.
  final String? cookPortraitUrl;
  final String city;

  /// Her street and her pin. Private: the customer sees the area and never
  /// these, and the operator reads them to send a captain to the right door.
  /// The kitchen cannot be dispatched without them, which is why they are
  /// required here and again at approval.
  final String streetAddress;
  final double? lat;
  final double? lng;

  bool get hasPin => lat != null && lng != null;

  /// Everything that is missing or wrong, in the order the form asks for it.
  ///
  /// A list, not just the first: the sentence under a disabled button has to
  /// name what is actually missing. Naming one thing while two others are also
  /// empty sends her to fix the wrong field, and naming a field she has already
  /// filled is worse than saying nothing.
  List<String> get problems {
    final List<String> out = <String>[];
    if (fullName.trim().length < 2) out.add('missing_name');
    if (Digits.only(phone).length < 10) out.add('invalid_phone');
    if (area.trim().length < 2) out.add('missing_area');
    if (streetAddress.trim().length < 5) out.add('missing_address');
    if ((lat == null) != (lng == null) || !hasPin) {
      out.add('missing_location');
    } else if (lat! < 22 || lat! > 32 || lng! < 24 || lng! > 37) {
      out.add('invalid_location');
    }
    if (cooks.trim().length < 2) out.add('missing_cooks');
    return out;
  }

  /// The first thing that is missing or wrong, as an error code the screen
  /// turns into a sentence. `null` means the form is ready to send.
  ///
  /// Same codes the database returns, so a client-side refusal and a server-side
  /// one read the same to her.
  String? get firstProblem => problems.isEmpty ? null : problems.first;

  /// Which field a code belongs to, so the form can put the sentence next to the
  /// thing she has to fix instead of at the bottom.
  static String? fieldFor(String? code) => switch (code) {
        'missing_name' => 'name',
        'invalid_phone' => 'phone',
        'missing_area' => 'area',
        'missing_address' => 'address',
        'missing_location' || 'invalid_location' => 'location',
        'missing_cooks' => 'cooks',
        _ => null,
      };
}

/// One dish as she edits it: the same row a customer reads, plus the id it has
/// (null while it is still new).
class KitchenDishDraft {
  const KitchenDishDraft({
    this.id,
    required this.kitchenId,
    required this.name,
    this.description = '',
    this.section = '',
    this.unit = '',
    this.parentId,
    required this.price,
    this.photoUrl,
    this.available = true,
    this.sortOrder = 0,
    this.prepMinutes,
  });

  final String? id;
  final String kitchenId;
  final String name;
  final String description;
  final String section;

  /// The unit picked from the admin's list. Empty leaves the column alone and
  /// the database default («كيلو») applies.
  final String unit;

  /// The head dish this one is a unit of, or null for a dish that stands alone.
  final String? parentId;

  final double price;
  final String? photoUrl;
  final bool available;
  final int sortOrder;

  /// Null until the cook says how long the dish takes. The editor refuses a null
  /// rather than saving one, for the same reason it refuses an empty unit.
  final int? prepMinutes;

  bool get isNew => id == null;

  /// The same validation the database enforces, so the screen refuses what the
  /// row would refuse instead of showing a failed insert.
  String? get firstProblem {
    if (name.trim().length < 2) return 'missing_name';
    if (price < 0) return 'invalid_price';
    // `unit` is `not null` in the database and a foreign key to the admin's
    // list. Omitting it made the insert fail with a 400 the screen reported as
    // a generic failure, so the rule lives here now and the editor says it in
    // place instead of closing on a failed save.
    if (unit.trim().isEmpty) return 'missing_unit';
    // `section` is the same shape as `unit`: `not null` and a foreign key to
    // `dish_sections(name)`. With the sections list failing to load, the sheet
    // saved an empty section, said «تم», and production refused the row — a
    // cook told her dish was saved when it never existed. The rule lives here,
    // next to the unit's, so the editor refuses it in place.
    if (section.trim().isEmpty) return 'missing_section';
    // The order's preparation time is the longest of its dishes. A dish with no
    // time would make that estimate unknown, so the dish is refused here where
    // the cook can fix it, instead of at checkout where nobody can.
    if (prepMinutes == null || prepMinutes! <= 0) return 'missing_prep';
    return null;
  }

  Map<String, dynamic> toMap() => <String, dynamic>{
        'kitchen_id': kitchenId,
        'name': name.trim(),
        'description': description.trim().isEmpty ? null : description.trim(),
        'section': section.trim(),
        'price': price,
        // Always sent, never omitted: the column is `not null` with a foreign
        // key to the admin's list, and an insert without it fails on production.
        'unit': unit.trim(),
        'parent_id': parentId,
        'photo_url': photoUrl,
        'available': available,
        'sort_order': sortOrder,
        // Sent as null when it is null: the column allows it, and the refusal
        // above is what stops a dish reaching it without a time.
        'prep_minutes': prepMinutes,
      };

  KitchenDishDraft copyWith({
    String? name,
    String? description,
    String? section,
    String? unit,
    String? parentId,
    double? price,
    String? photoUrl,
    bool? available,
    int? prepMinutes,
  }) =>
      KitchenDishDraft(
        id: id,
        kitchenId: kitchenId,
        name: name ?? this.name,
        description: description ?? this.description,
        section: section ?? this.section,
        unit: unit ?? this.unit,
        parentId: parentId ?? this.parentId,
        price: price ?? this.price,
        photoUrl: photoUrl ?? this.photoUrl,
        available: available ?? this.available,
        sortOrder: sortOrder,
        prepMinutes: prepMinutes ?? this.prepMinutes,
      );

  factory KitchenDishDraft.fromDish(KitchenDish dish) => KitchenDishDraft(
        id: dish.id,
        kitchenId: dish.kitchenId,
        name: dish.name,
        description: dish.description ?? '',
        section: dish.section,
        unit: dish.unit,
        parentId: dish.parentId,
        price: dish.price,
        photoUrl: dish.photoUrl,
        available: dish.available,
        sortOrder: dish.sortOrder,
      );
}

/// What became of an edit she asked for.
enum KitchenChangeStatus { pending, approved, rejected }

/// One store edit, waiting for the operator or answered by them.
///
/// Every change to a live shop goes through the operator — that is his rule — so
/// the shop keeps serving the values it has until a request is approved. This is
/// the object the settings screen reads to decide which of its four states to
/// draw: editable, waiting, rejected with a note, or approved.
class KitchenChangeRequest {
  const KitchenChangeRequest({
    required this.id,
    required this.kitchenId,
    required this.status,
    this.payload = const <String, dynamic>{},
    this.adminNote,
    this.submittedAt,
    this.reviewedAt,
  });

  final String id;
  final String kitchenId;
  final KitchenChangeStatus status;

  /// Only the keys that were allowed at submit. Read it through
  /// [KitchenChangeDraft.fromPayload] when the screen needs to prefill a form.
  final Map<String, dynamic> payload;

  /// The operator's words on a rejection, shown to her as they wrote them.
  final String? adminNote;
  final DateTime? submittedAt;
  final DateTime? reviewedAt;

  bool get isPending => status == KitchenChangeStatus.pending;
  bool get isRejected => status == KitchenChangeStatus.rejected;

  factory KitchenChangeRequest.fromMap(Map<String, dynamic> map) {
    final String raw = Json.str(map['status'], 'pending');
    return KitchenChangeRequest(
      id: Json.str(map['id']),
      kitchenId: Json.str(map['kitchen_id']),
      status: switch (raw) {
        'approved' => KitchenChangeStatus.approved,
        'rejected' => KitchenChangeStatus.rejected,
        _ => KitchenChangeStatus.pending,
      },
      payload: map['payload'] is Map
          ? Json.map(map['payload'])
          : const <String, dynamic>{},
      adminNote: Json.strOrNull(map['admin_note']),
      submittedAt: Json.dateOrNull(map['submitted_at'] ?? map['created_at']),
      reviewedAt: Json.dateOrNull(map['reviewed_at']),
    );
  }
}

/// The fields she is allowed to ask for, and nothing else.
///
/// The list lives here as well as in the database on purpose: the server is the
/// authority — it rejects an unknown key at submit — and this copy is what stops
/// the client ever sending one. A field that is not named here cannot reach the
/// payload, which is a stronger guarantee than remembering not to add it.
const List<String> kKitchenChangeFields = <String>[
  'name',
  'description',
  'area',
  'city',
  'cover_url',
  'photo_urls',
  'cook_portrait_url',
  'cook_name',
  'min_order',
  'prep_minutes',
  // The address group. It is written into `kitchen_pickup` on approval and never
  // into `kitchens`, and no customer path renders any of it: she types her own
  // door, the platform never shows it.
  'street_address',
  'lat',
  'lng',
];

/// What she is asking to change. A null field means "leave this as it is".
///
/// Not a free map: every value is named, so the payload can only ever contain
/// [kKitchenChangeFields], and the address travels as one group because a street
/// without a pin is a place nobody can deliver to.
class KitchenChangeDraft {
  const KitchenChangeDraft({
    this.name,
    this.description,
    this.area,
    this.city,
    this.coverUrl,
    this.photoUrls,
    this.cookPortraitUrl,
    this.cookName,
    this.minOrder,
    this.prepMinutes,
    this.streetAddress,
    this.lat,
    this.lng,
  });

  final String? name;
  final String? description;
  final String? area;
  final String? city;
  final String? coverUrl;
  final List<String>? photoUrls;
  final String? cookPortraitUrl;
  final String? cookName;
  final double? minOrder;
  final int? prepMinutes;
  final String? streetAddress;
  final double? lat;
  final double? lng;

  bool get _hasAddress => streetAddress != null || lat != null || lng != null;

  /// The first thing wrong with it, or null. The same rules the function applies,
  /// said early so she is not told «رفض» for something we could see here.
  String? get firstProblem {
    if (name != null && name!.trim().length < 2) return 'missing_name';
    if (area != null && area!.trim().length < 2) return 'missing_area';
    if (streetAddress != null && streetAddress!.trim().length < 5)
      return 'missing_address';
    if (_hasAddress && (streetAddress == null || lat == null || lng == null)) {
      return 'missing_location';
    }
    if (minOrder != null && minOrder! < 0) return 'invalid_price';
    if (prepMinutes != null && prepMinutes! < 0) return 'invalid_qty';
    if (toPayload().isEmpty) return 'empty_cart';
    return null;
  }

  Map<String, dynamic> toPayload() {
    final Map<String, dynamic> payload = <String, dynamic>{
      if (name != null) 'name': name!.trim(),
      if (description != null) 'description': description!.trim(),
      if (area != null) 'area': area!.trim(),
      if (city != null) 'city': city!.trim(),
      if (coverUrl != null) 'cover_url': coverUrl,
      if (photoUrls != null) 'photo_urls': photoUrls,
      if (cookPortraitUrl != null) 'cook_portrait_url': cookPortraitUrl,
      if (cookName != null) 'cook_name': cookName!.trim(),
      if (minOrder != null) 'min_order': minOrder,
      if (prepMinutes != null) 'prep_minutes': prepMinutes,
      if (streetAddress != null) 'street_address': streetAddress!.trim(),
      if (lat != null) 'lat': lat,
      if (lng != null) 'lng': lng,
    };
    return <String, dynamic>{
      for (final MapEntry<String, dynamic> e in payload.entries)
        if (kKitchenChangeFields.contains(e.key)) e.key: e.value,
    };
  }

  /// Rebuilds a draft from a request's payload, so a rejected request can be
  /// corrected rather than retyped.
  factory KitchenChangeDraft.fromPayload(Map<String, dynamic> payload) =>
      KitchenChangeDraft(
        name: Json.strOrNull(payload['name']),
        description: Json.strOrNull(payload['description']),
        area: Json.strOrNull(payload['area']),
        city: Json.strOrNull(payload['city']),
        coverUrl: Json.strOrNull(payload['cover_url']),
        photoUrls: payload['photo_urls'] is List
            ? (payload['photo_urls'] as List<dynamic>)
                .map((dynamic v) => '$v')
                .toList()
            : null,
        cookPortraitUrl: Json.strOrNull(payload['cook_portrait_url']),
        cookName: Json.strOrNull(payload['cook_name']),
        minOrder: payload['min_order'] == null
            ? null
            : Json.dbl(payload['min_order']),
        prepMinutes: payload['prep_minutes'] == null
            ? null
            : Json.integer(payload['prep_minutes']),
        streetAddress: Json.strOrNull(payload['street_address']),
        lat: payload['lat'] == null ? null : Json.dbl(payload['lat']),
        lng: payload['lng'] == null ? null : Json.dbl(payload['lng']),
      );
}

/// Where a signed-in customer stands with her own kitchen.
///
/// One answer, read once, from the same tables the storefront and the panel use —
/// there is no second flag. `none` is the only state that shows «افتحي مطبخك»,
/// because for everyone else that button is a lie about her own account.
enum KitchenOwnerState { none, pending, approved, rejected }

class KitchenOwnerStatus {
  const KitchenOwnerStatus({
    required this.state,
    this.submittedAt,
    this.note,
    this.kitchenId,
    this.kitchenName,
  });

  final KitchenOwnerState state;
  final DateTime? submittedAt;

  /// The operator's words on a rejection, shown to her as-is.
  final String? note;
  final String? kitchenId;
  final String? kitchenName;

  bool get hasKitchen =>
      state == KitchenOwnerState.approved && (kitchenId ?? '').isNotEmpty;

  factory KitchenOwnerStatus.fromMap(Map<String, dynamic> map) {
    final String raw = Json.str(map['state'], 'none');
    final KitchenOwnerState state = switch (raw) {
      'pending' => KitchenOwnerState.pending,
      'approved' => KitchenOwnerState.approved,
      'rejected' => KitchenOwnerState.rejected,
      _ => KitchenOwnerState.none,
    };
    return KitchenOwnerStatus(
      state: state,
      submittedAt: Json.dateOrNull(map['submitted_at']),
      note: Json.strOrNull(map['note']),
      kitchenId: Json.strOrNull(map['kitchen_id']),
      kitchenName: Json.strOrNull(map['kitchen_name']),
    );
  }
}
