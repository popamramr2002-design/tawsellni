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
    this.photoUrls = const <String>[],
    this.isOpen = true,
    this.minOrder = 0,
    this.deliveryFee = 0,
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
  final List<String> photoUrls;
  final bool isOpen;
  final double minOrder;
  final double deliveryFee;
  final int prepMinutes;
  final int sortOrder;
  final DateTime? createdAt;

  /// A kitchen the operator paused, or one that closed for the night, still
  /// appears in the list — it is simply not orderable. Hiding it would make a
  /// favourite vanish without explanation.
  bool get orderable => isOpen;

  factory Kitchen.fromMap(Map<String, dynamic> map) => Kitchen(
        id: Json.str(map['id']),
        name: Json.str(map['name']),
        area: Json.str(map['area']),
        city: Json.str(map['city']),
        description: Json.str(map['description']),
        coverUrl: Json.strOrNull(map['cover_url']),
        photoUrls: Json.strings(map['photo_urls']),
        isOpen: Json.boolean(map['is_open'], true),
        minOrder: Json.dbl(map['min_order']),
        deliveryFee: Json.dbl(map['delivery_fee']),
        prepMinutes: Json.integer(map['prep_minutes']),
        sortOrder: Json.integer(map['sort_order']),
        createdAt: Json.dateOrNull(map['created_at']),
      );
}

/// One dish on a kitchen's menu. `available` is the operator's switch: an
/// unavailable dish stays visible and priced but cannot be added, which is what
/// a customer needs to see at 9pm when the cook has run out.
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
  });

  final String id;
  final String kitchenId;
  final String name;
  final String? description;

  /// The grouping on the kitchen page. Empty means the default section.
  final String section;
  final double price;
  final String? photoUrl;
  final bool available;
  final int sortOrder;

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
      );

  /// Stored inside `kitchen_orders.items` and inside the cart snapshot.
  Map<String, dynamic> toMap() => <String, dynamic>{
        'dish_id': id,
        'kitchen_id': kitchenId,
        'name': name,
        'price': price,
        'photo_url': photoUrl,
      };
}

enum KitchenOrderStatus { pending, accepted, preparing, onTheWay, delivered, cancelled, rejected }

extension KitchenOrderStatusX on KitchenOrderStatus {
  /// The value stored in `kitchen_orders.status`.
  String get wire => switch (this) {
        KitchenOrderStatus.onTheWay => 'on_the_way',
        _ => name,
      };

  /// The `l10n` key for this state, resolved by the screen that shows it.
  String get labelKey => 'kitchenOrderStatus_$wire';
}

KitchenOrderStatus kitchenOrderStatusFrom(String raw) {
  for (final KitchenOrderStatus status in KitchenOrderStatus.values) {
    if (status.wire == raw || status.name == raw) return status;
  }
  return KitchenOrderStatus.pending;
}

/// A line as stored in `kitchen_orders.items`: a snapshot, so an edited price
/// never rewrites what a customer already paid.
class KitchenOrderItem {
  const KitchenOrderItem({
    required this.dishId,
    required this.name,
    required this.qty,
    required this.unitPrice,
  });

  final String dishId;
  final String name;
  final int qty;
  final double unitPrice;

  double get total => unitPrice * qty;

  factory KitchenOrderItem.fromMap(Map<String, dynamic> map) => KitchenOrderItem(
        dishId: Json.str(map['dish_id']),
        name: Json.str(map['name']),
        qty: Json.integer(map['qty'], 1),
        unitPrice: Json.dbl(map['price'], Json.dbl(map['unit_price'])),
      );

  Map<String, dynamic> toMap() => <String, dynamic>{
        'dish_id': dishId,
        'name': name,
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
  });

  final String id;
  final String label;
  final String details;
  final bool isDefault;

  factory KitchenAddress.fromMap(Map<String, dynamic> map) => KitchenAddress(
        id: Json.str(map['id']),
        label: Json.str(map['label']),
        details: Json.str(map['details']),
        isDefault: Json.boolean(map['is_default']),
      );

  Map<String, dynamic> toMap() => <String, dynamic>{
        'id': id,
        'label': label,
        'details': details,
        'is_default': isDefault,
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

  double get subtotal =>
      items.fold<double>(0, (double sum, KitchenOrderItem item) => sum + item.total);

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
  });

  final String id;
  final String userId;
  final String kitchenId;
  final KitchenOrderStatus status;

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

  double get payableSubtotal => (subtotal - discount).clamp(0, subtotal).toDouble();

  /// An empty cart pays nothing: no delivery and no service fee until there is
  /// something to deliver.
  double get total => isEmpty ? 0 : payableSubtotal + deliveryFee + serviceFee;

  bool get meetsMinimum => subtotal >= minOrder;

  double get missingForMinimum => meetsMinimum ? 0 : minOrder - subtotal;

  factory KitchenTotals.of(Kitchen kitchen, double subtotal, {double discount = 0}) =>
      KitchenTotals(
        subtotal: subtotal,
        deliveryFee: kitchen.deliveryFee,
        serviceFee: 0,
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
    this.city = '',
  });

  final String fullName;
  final String phone;
  final String area;
  final String cooks;
  final List<String> photoUrls;
  final String city;

  /// The first thing that is missing or wrong, as an error code the screen
  /// turns into a sentence. `null` means the form is ready to send.
  String? get firstProblem {
    if (fullName.trim().length < 2) return 'missing_name';
    if (phone.replaceAll(RegExp('[^0-9]'), '').length < 10) return 'invalid_phone';
    if (area.trim().length < 2) return 'missing_area';
    if (cooks.trim().length < 2) return 'missing_cooks';
    return null;
  }
}
