import '../../../../core/l10n/app_ar_strings.dart';
import '../../../../core/settings/service_fees.dart';
import '../../../../core/utils/json_utils.dart';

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
    this.isOpenNow,
    this.opensNextAt,
    this.closesNextAt,
    this.minOrder = 0,
    this.deliveryFee = 0,
    this.serviceFee = 0,
    this.prepMinutes = 0,
    this.sortOrder = 0,
    this.createdAt,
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

  /// The clock, from `kitchen_cards.is_open_now` (migration 20270166).
  ///
  /// Null is the honest answer when the column is not there — demo mode, or a
  /// database that has not had the migration applied — and every screen treats
  /// it as "no clock", never as closed. `isOpen` remains her switch; this is her
  /// switch **and** her week.
  final bool? isOpenNow;

  /// When she next opens, from `kitchen_cards.opens_next_at`. Null when she has
  /// no week set, because then there is no next opening to name.
  final DateTime? opensNextAt;

  /// When the window she is in shuts, from `kitchen_cards.closes_next_at`
  /// (migration 20270173).
  ///
  /// The other half of the sentence: «مفتوح لحد 11:00 م» is what tells a
  /// customer he has time to choose. Null when she is open with no week set (her
  /// switch alone decides, and there is no closing time to name) and when the
  /// column is not there yet — a card with no closing time reads exactly as it
  /// does tonight.
  final DateTime? closesNextAt;
  final double minOrder;
  final double deliveryFee;

  /// The platform's cut, a column on the kitchen row that
  /// `place_kitchen_order` adds to every order. It was missing from this entity,
  /// so the client could not print it and the total looked 3 ج.م too high.
  final double serviceFee;
  final int prepMinutes;
  final int sortOrder;
  final DateTime? createdAt;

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
        isOpenNow: map['is_open_now'] == null ? null : Json.boolean(map['is_open_now']),
        opensNextAt: Json.dateOrNull(map['opens_next_at']),
        closesNextAt: Json.dateOrNull(map['closes_next_at']),
        minOrder: Json.dbl(map['min_order']),
        deliveryFee: Json.dbl(map['delivery_fee']),
        serviceFee: Json.dbl(map['service_fee']),
        prepMinutes: Json.integer(map['prep_minutes']),
        sortOrder: Json.integer(map['sort_order']),
        createdAt: Json.dateOrNull(map['created_at']),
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
    this.photoUrl,
    this.available = true,
    this.sortOrder = 0,
    this.prepMinutes,
    this.unit = '',
    this.isToday = false,
  });

  final String id;
  final String kitchenId;
  final String name;
  final String? description;

  /// How it is sold: كيلو, طبق, صينية — a row from the admin's `dish_units`
  /// (20270134, 20270138). Never free text and never invented here: the cook
  /// picks from that list, and a dish that is available with no unit is refused
  /// by the database (20270211), because the receipt has a unit column and a
  /// blank there is a receipt the customer cannot check.
  final String unit;

  /// She cooked it today (20270216). Separate from [available]: a dish can be on
  /// the menu and not today, or today and sold out by noon.
  final bool isToday;

  /// The grouping on the kitchen page. Empty means the default section.
  final String section;
  final double price;
  final String? photoUrl;
  final bool available;
  final int sortOrder;

  /// How long this dish takes her to cook, in minutes (migration 20270174).
  ///
  /// Null means she has not said, and an order containing it is estimated from
  /// its other lines rather than from a guess. The customer reads it on the dish,
  /// so a number here is a promise made in public.
  final int? prepMinutes;

  factory KitchenDish.fromMap(Map<String, dynamic> map) => KitchenDish(
        id: Json.str(map['id']),
        kitchenId: Json.str(map['kitchen_id']),
        name: Json.str(map['name']),
        description: Json.strOrNull(map['description']),
        section: Json.str(map['section']),
        price: Json.dbl(map['price']),
        photoUrl: Json.strOrNull(map['photo_url']),
        available: Json.boolean(map['available'], true),
        sortOrder: Json.integer(map['sort_order']),
        prepMinutes:
            map['prep_minutes'] == null ? null : Json.integer(map['prep_minutes']),
        unit: Json.str(map['unit']),
        isToday: Json.boolean(map['is_today']),
      );

  /// Stored inside `kitchen_orders.items` and inside the cart snapshot.
  Map<String, dynamic> toMap() => <String, dynamic>{
        'dish_id': id,
        'kitchen_id': kitchenId,
        'name': name,
        'price': price,
        'photo_url': photoUrl,
        'unit': unit,
        'is_today': isToday,
      };
}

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
  /// The value stored in `kitchen_orders.status`.
  String get wire => switch (this) {
        KitchenOrderStatus.onTheWay => 'on_the_way',
        KitchenOrderStatus.dispatchStalled => 'dispatch_stalled',
        _ => name,
      };

  /// The `l10n` key for this state, resolved by the screen that shows it.
  String get labelKey => 'kitchenOrderStatus_$wire';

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
    this.isOpenNow,
    this.opensNextAt,
    this.closesNextAt,
  });

  final String id;
  final String name;
  final String area;

  /// Her switch. Her week never moves it.
  final bool isOpen;
  final String memberRole;

  /// Her switch AND her week, as the server answered.
  ///
  /// Null when the database has no clock yet (20270171 unapplied) or no row
  /// carried the column. Null must read as "no clock", never as closed: a
  /// woman cooking right now must not be told «مقفولة» because a column is
  /// missing. This is the same rule the storefront card follows.
  final bool? isOpenNow;

  /// When she next opens, when her week says she is closed right now. Null
  /// when she is open, when no week is set, and when the column is absent.
  final DateTime? opensNextAt;

  /// When her open window shuts (migration 20270173), so her own panel can say
  /// «مفتوح لحد 11:00 م» with the same number the customer reads.
  final DateTime? closesNextAt;

  factory CookKitchen.fromMap(Map<String, dynamic> map) => CookKitchen(
        id: Json.str(map['kitchen_id']),
        name: Json.str(map['name']),
        area: Json.str(map['area']),
        isOpen: Json.boolean(map['is_open']),
        memberRole: Json.str(map['member_role'], 'cook'),
        isOpenNow: map['is_open_now'] == null ? null : Json.boolean(map['is_open_now']),
        opensNextAt: Json.dateOrNull(map['opens_next_at']),
        closesNextAt: Json.dateOrNull(map['closes_next_at']),
      );

  CookKitchen copyWith(
          {bool? isOpen, bool? isOpenNow, DateTime? opensNextAt, DateTime? closesNextAt}) =>
      CookKitchen(
        id: id,
        name: name,
        area: area,
        isOpen: isOpen ?? this.isOpen,
        memberRole: memberRole,
        isOpenNow: isOpenNow ?? this.isOpenNow,
        opensNextAt: opensNextAt ?? this.opensNextAt,
        closesNextAt: closesNextAt ?? this.closesNextAt,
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
    this.sizeId,
    this.sizeName,
    this.addons = const <KitchenOrderAddon>[],
  });

  final String dishId;
  final String name;
  final int qty;
  final double unitPrice;

  /// The unit frozen at the moment the order was placed (20270211). The client
  /// sends nothing here: the server reads it off the dish, so a dish that later
  /// changes from كيلو to طبق does not rewrite a receipt the customer already
  /// holds. Empty only on rows written before the freeze.
  final String unit;

  /// The size she chose, frozen (20270215). Null on a dish with no sizes and on
  /// every line written before sizes existed.
  final String? sizeId;
  final String? sizeName;

  /// The extras she ticked, with their own prices frozen beside them. Charged
  /// once per line, which is why this is not multiplied by [qty].
  final List<KitchenOrderAddon> addons;

  double get addonsTotal =>
      addons.fold<double>(0, (double sum, KitchenOrderAddon a) => sum + a.price);

  /// What the line is worth: the size's price times the quantity, plus the
  /// extras, which are charged once.
  double get total => (unitPrice * qty) + addonsTotal;

  factory KitchenOrderItem.fromMap(Map<String, dynamic> map) =>
      KitchenOrderItem(
        dishId: Json.str(map['dish_id']),
        name: Json.str(map['name']),
        qty: Json.integer(map['qty'], 1),
        unitPrice: Json.dbl(map['price'], Json.dbl(map['unit_price'])),
        unit: Json.str(map['unit']),
      );

  Map<String, dynamic> toMap() => <String, dynamic>{
        'dish_id': dishId,
        'name': name,
        'qty': qty,
        'price': unitPrice,
        'unit': unit,
        if (sizeId != null) 'size_id': sizeId,
        'addons': <String>[for (final KitchenOrderAddon a in addons) a.id],
      };
}

/// One size a dish is sold in: its own name, its own price, its own unit
/// (20270215). «نص كيلو» and «كيلو» are two sizes of one dish, not two dishes.
class DishSize {
  const DishSize({
    required this.id,
    required this.name,
    required this.unit,
    required this.price,
    this.available = true,
    this.sortOrder = 0,
  });

  final String id;
  final String name;
  final String unit;
  final double price;
  final bool available;
  final int sortOrder;

  factory DishSize.fromMap(Map<String, dynamic> map) => DishSize(
        id: Json.str(map['id']),
        name: Json.str(map['name']),
        unit: Json.str(map['unit']),
        price: Json.dbl(map['price']),
        available: Json.boolean(map['available'], true),
        sortOrder: Json.integer(map['sort_order']),
      );
}

/// A priced extra on a dish, ticked at order time and frozen onto the line with
/// its price (20270215).
class DishAddon {
  const DishAddon({
    required this.id,
    required this.name,
    required this.price,
    this.available = true,
    this.sortOrder = 0,
  });

  final String id;
  final String name;
  final double price;
  final bool available;
  final int sortOrder;

  factory DishAddon.fromMap(Map<String, dynamic> map) => DishAddon(
        id: Json.str(map['id']),
        name: Json.str(map['name']),
        price: Json.dbl(map['price']),
        available: Json.boolean(map['available'], true),
        sortOrder: Json.integer(map['sort_order']),
      );
}

/// The sizes and the extras of one dish, read together because the dish page
/// draws them together and two round trips for one card is one too many.
class DishExtras {
  const DishExtras({this.sizes = const <DishSize>[], this.addons = const <DishAddon>[]});

  final List<DishSize> sizes;
  final List<DishAddon> addons;

  bool get isEmpty => sizes.isEmpty && addons.isEmpty;

  static const DishExtras none = DishExtras();

  factory DishExtras.fromMaps({
    required List<Map<String, dynamic>> sizes,
    required List<Map<String, dynamic>> addons,
  }) =>
      DishExtras(
        sizes: sizes.map(DishSize.fromMap).toList(growable: false),
        addons: addons.map(DishAddon.fromMap).toList(growable: false),
      );
}

/// One frozen extra on an order line: its id, its name and the price it was
/// charged at. The name is stored, not looked up, so a renamed add-on does not
/// rewrite an old receipt.
class KitchenOrderAddon {
  const KitchenOrderAddon({required this.id, required this.name, required this.price});

  final String id;
  final String name;
  final double price;

  factory KitchenOrderAddon.fromMap(Map<String, dynamic> map) => KitchenOrderAddon(
        id: Json.str(map['id']),
        name: Json.str(map['name']),
        price: Json.dbl(map['price']),
      );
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
    this.paidPercent = 100,
    this.slotLabel,
    this.notes,
  });

  final String kitchenId;
  final List<KitchenOrderItem> items;
  final KitchenAddress address;
  final String paymentMethod;
  final String? couponCode;
  final String? idempotencyKey;

  /// What he chose to pay now: 50, 75 or 100 of the order value (20270204).
  final int paidPercent;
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
    this.readyAt,
    this.paidPercent = 100,
    this.paidAmount,
    this.dueAmount,
    this.reference = '',
  });

  final String id;

  /// The order number the customer reads down the phone — `K-0001` (20270212).
  ///
  /// Written once by the database on insert and never recomputed, so it is the
  /// one thing on this row that is safe to say out loud. Empty when the row was
  /// read through a select that does not include the column yet, which is why
  /// the receipt prints it only when it has one.
  final String reference;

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

  /// When she promised the food would be ready (migration 20270174).
  ///
  /// Stored on the order rather than recomputed from the dishes: a promise made
  /// at accept must not move because a dish was re-timed afterwards. Null for an
  /// order accepted before the column existed, and the screen then says nothing
  /// rather than inventing a time.
  final DateTime? readyAt;

  /// What he chose to pay now: 50, 75 or 100 of the order value (20270176).
  ///
  /// Stored on the order, never recomputed: a percentage that moves because the
  /// admin edited the list afterwards would rewrite a promise already made.
  final int paidPercent;

  /// The three numbers the receipt shows. Null on an order written before the
  /// columns existed, and the screens then show the total alone rather than
  /// inventing a split.
  final double? paidAmount;
  final double? dueAmount;

  /// True only when the row actually carries a split to show.
  bool get hasSplit => paidAmount != null && dueAmount != null;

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
        readyAt: readyAt,
      );

  factory KitchenOrder.fromMap(Map<String, dynamic> map) => KitchenOrder(
        id: Json.str(map['id']),
        reference: Json.str(map['reference']),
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
        readyAt: Json.dateOrNull(map['ready_at']),
        customerName: Json.strOrNull(map['customer_name']),
        paidPercent: Json.integer(map['paid_percent'], 100),
        paidAmount: map['paid_amount'] == null ? null : Json.dbl(map['paid_amount']),
        dueAmount: map['due_amount'] == null ? null : Json.dbl(map['due_amount']),
      );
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
        // From the panel's `service_fees` row, like every other service. The
        // kitchen's own `service_fee` column shipped with `default 3` and was
        // read here, so the cart showed a fee nobody chose (20270210).
        serviceFee: ServiceFees.forService('kitchen'),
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
    if (phone.replaceAll(RegExp('[^0-9]'), '').length < 10)
      out.add('invalid_phone');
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
    required this.price,
    this.photoUrl,
    this.available = true,
    this.sortOrder = 0,
    this.prepMinutes,
    this.unit = '',
    this.isToday = false,
  });

  final String? id;
  final String kitchenId;
  final String name;
  final String description;
  final String section;

  /// The unit she picked from the admin's list. Empty means she has not picked
  /// one. The column has no default any more (20270211 dropped it) and carries a
  /// foreign key to `dish_units(name)`, so an empty one is refused by the row
  /// itself — which is why `toMap` writes it even when empty instead of leaving
  /// it out: the field the form checks and the field the row checks are the same
  /// one.
  final String unit;
  final double price;
  final String? photoUrl;
  final bool available;
  final int sortOrder;

  /// The promise she makes per dish. Null when she has not set one, which the
  /// order maths skips and the form says out loud.
  final int? prepMinutes;

  /// Whether she cooked it today (20270216). Separate from [available].
  final bool isToday;

  bool get isNew => id == null;

  /// The same validation the database enforces, so the screen refuses what the
  /// row would refuse instead of showing a failed insert.
  String? get firstProblem {
    if (name.trim().length < 2) return 'missing_name';
    if (price < 0) return 'invalid_price';
    // The same bound the column carries (1-240), refused here so she reads a
    // sentence instead of a failed insert.
    if (prepMinutes != null && (prepMinutes! < 1 || prepMinutes! > 240)) {
      return 'invalid_prep_minutes';
    }
    // The same rule the row enforces: a dish a customer can order has a unit.
    if (available && unit.trim().isEmpty) return 'missing_unit';
    // And a category: `kitchen_dishes.section` is a foreign key to the admin's
    // list (20270138), so an empty one is refused by the row, not by a form.
    if (section.trim().isEmpty) return 'missing_section';
    return null;
  }

  Map<String, dynamic> toMap() => <String, dynamic>{
        'kitchen_id': kitchenId,
        'name': name.trim(),
        'description': description.trim().isEmpty ? null : description.trim(),
        'section': section.trim(),
        'price': price,
        'photo_url': photoUrl,
        'available': available,
        'sort_order': sortOrder,
        'prep_minutes': prepMinutes,
        'unit': unit.trim(),
        'is_today': isToday,
      };

  KitchenDishDraft copyWith({
    String? name,
    String? description,
    String? section,
    double? price,
    String? photoUrl,
    bool? available,
    int? prepMinutes,
    String? unit,
    bool? isToday,
  }) =>
      KitchenDishDraft(
        id: id,
        kitchenId: kitchenId,
        name: name ?? this.name,
        description: description ?? this.description,
        section: section ?? this.section,
        price: price ?? this.price,
        photoUrl: photoUrl ?? this.photoUrl,
        available: available ?? this.available,
        sortOrder: sortOrder,
        prepMinutes: prepMinutes ?? this.prepMinutes,
        unit: unit ?? this.unit,
        isToday: isToday ?? this.isToday,
      );

  factory KitchenDishDraft.fromDish(KitchenDish dish) => KitchenDishDraft(
        id: dish.id,
        kitchenId: dish.kitchenId,
        name: dish.name,
        description: dish.description ?? '',
        section: dish.section,
        price: dish.price,
        photoUrl: dish.photoUrl,
        available: dish.available,
        sortOrder: dish.sortOrder,
        prepMinutes: dish.prepMinutes,
        unit: dish.unit,
        isToday: dish.isToday,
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

/// One day of her week: when she opens and when she closes.
///
/// `weekday` is 0 = Sunday, matching `extract(dow ...)` in the database, so the
/// app and `kitchen_open_now` count days the same way. `closesAt` earlier than
/// `opensAt` means the window runs past midnight — a home kitchen cooking 18:00
/// to 02:00 is the normal case, not an edge case.
class KitchenHoursDay {
  const KitchenHoursDay({
    required this.weekday,
    required this.opensAt,
    required this.closesAt,
  });

  final int weekday;
  final TimeOfDayValue opensAt;
  final TimeOfDayValue closesAt;

  bool get runsPastMidnight => closesAt.minutes <= opensAt.minutes;

  Map<String, dynamic> toMap() => <String, dynamic>{
        'weekday': weekday,
        'opens_at': opensAt.wire,
        'closes_at': closesAt.wire,
      };

  factory KitchenHoursDay.fromMap(Map<String, dynamic> map) => KitchenHoursDay(
        weekday: Json.integer(map['weekday']),
        opensAt: TimeOfDayValue.parse(Json.str(map['opens_at'])),
        closesAt: TimeOfDayValue.parse(Json.str(map['closes_at'])),
      );
}

/// A time of day without a date, kept as minutes so the arithmetic is integer
/// arithmetic and there is no timezone to get wrong: `08:30` is 510.
class TimeOfDayValue {
  const TimeOfDayValue(this.minutes);

  final int minutes;

  int get hour => minutes ~/ 60;
  int get minute => minutes % 60;

  /// `HH:MM` — the shape `time` accepts, and the shape the app writes.
  String get wire =>
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

  /// `6:00 م` — how a time is said out loud here. The wire shape stays 24-hour
  /// because that is what `time` accepts; this is what she reads.
  String get display {
    final int h12 = hour % 12 == 0 ? 12 : hour % 12;
    final String suffix = hour < 12
        ? (kArabicStrings['timeSuffixAm'] ?? '')
        : (kArabicStrings['timeSuffixPm'] ?? '');
    return '$h12:${minute.toString().padLeft(2, '0')} $suffix';
  }

  static TimeOfDayValue parse(String raw) {
    final List<String> parts = raw.split(':');
    if (parts.length < 2) return const TimeOfDayValue(0);
    final int h = int.tryParse(parts[0]) ?? 0;
    final int m = int.tryParse(parts[1]) ?? 0;
    return TimeOfDayValue((h.clamp(0, 23) * 60) + m.clamp(0, 59));
  }

  @override
  bool operator ==(Object other) => other is TimeOfDayValue && other.minutes == minutes;

  @override
  int get hashCode => minutes.hashCode;
}

/// The clock time a window shuts, in the one format the app prints everywhere
/// else («11:00 م»).
///
/// Pure, and separate from the sentence, because the sentence belongs in the ARB
/// and the formatting belongs in a test: the closing time is read in a hurry, and
/// a 24-hour «23:00» on a card that says «11:00 م» everywhere else is the kind of
/// mismatch nobody reports and everybody notices.
String kitchenClockTime(DateTime at) {
  final DateTime local = at.toLocal();
  return TimeOfDayValue(local.hour * 60 + local.minute).display;
}

/// The closing time of a window. Same formatter, named for its one caller.
String kitchenClosingTime(DateTime closesAt) => kitchenClockTime(closesAt);

/// «يفتح بكرة 6:00 م» — when a closed kitchen opens next, in words a customer
/// reads without doing calendar arithmetic.
///
/// Pure, and tested at each boundary, because the three cases that matter are the
/// three that go wrong silently: today, tomorrow, and later this week. A kitchen
/// that does not cook tomorrow must name the day it does, not "tomorrow".
String kitchenOpeningLabel(DateTime opensAt, DateTime now) {
  final DateTime openLocal = opensAt.toLocal();
  final DateTime nowLocal = now.toLocal();
  final int days = DateTime(openLocal.year, openLocal.month, openLocal.day)
      .difference(DateTime(nowLocal.year, nowLocal.month, nowLocal.day))
      .inDays;
  final String time = TimeOfDayValue(openLocal.hour * 60 + openLocal.minute).display;

  if (days <= 0) {
    return '${kArabicStrings['kitchenOpensToday'] ?? ''} $time';
  }
  if (days == 1) {
    return '${kArabicStrings['kitchenOpensTomorrow'] ?? ''} $time';
  }
  // A weekday name is enough inside the week; beyond it, a date is what is true.
  if (days < 7) {
    final String day = kArabicStrings['cookDay_${openLocal.weekday % 7}'] ?? '';
    return '$day $time';
  }
  final String day = kArabicStrings['cookDay_${openLocal.weekday % 7}'] ?? '';
  return '$day ${openLocal.day}/${openLocal.month} · $time';
}
