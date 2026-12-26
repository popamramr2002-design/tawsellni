import '../../../../core/utils/json_utils.dart';

/// Delivery address chosen at checkout, built from the rider's address book.
/// The backend stores the chosen one as JSONB inside `grocery_orders.address`,
/// so the driver's copy carries the written address and the pin.
class GroceryAddress {
  const GroceryAddress({
    required this.id,
    required this.label,
    required this.details,
    this.isDefault = false,
    this.phone = '',
    this.lat,
    this.lng,
  });

  final String id;

  /// «البيت»، «العمل»، or the name the rider typed.
  final String label;

  /// The written address — never coordinates.
  final String details;
  final bool isDefault;

  /// The number the driver calls for this order.
  final String phone;

  /// The map pin, when the rider dropped one.
  final double? lat;
  final double? lng;

  GroceryAddress copyWith({String? label, String? details, String? phone}) =>
      GroceryAddress(
        id: id,
        label: label ?? this.label,
        details: details ?? this.details,
        isDefault: isDefault,
        phone: phone ?? this.phone,
        lat: lat,
        lng: lng,
      );

  factory GroceryAddress.fromMap(Map<String, dynamic> map) => GroceryAddress(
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

enum GroceryOrderStatus {
  pending,
  confirmed,
  preparing,
  onTheWay,
  delivered,
  cancelled
}

extension GroceryOrderStatusX on GroceryOrderStatus {
  String get label => switch (this) {
        GroceryOrderStatus.pending => 'قيد المراجعة',
        GroceryOrderStatus.confirmed => 'تم التأكيد',
        GroceryOrderStatus.preparing => 'جاري التجهيز',
        GroceryOrderStatus.onTheWay => 'في الطريق',
        GroceryOrderStatus.delivered => 'تم التسليم',
        GroceryOrderStatus.cancelled => 'ملغي',
      };

  /// Wire name used by `grocery_orders.status`.
  String get wire => switch (this) {
        GroceryOrderStatus.onTheWay => 'on_the_way',
        _ => name,
      };
}

GroceryOrderStatus groceryStatusFrom(String raw) {
  for (final GroceryOrderStatus status in GroceryOrderStatus.values) {
    if (status.wire == raw || status.name == raw) return status;
  }
  return GroceryOrderStatus.pending;
}

/// A line as stored inside `grocery_orders.items` (JSONB, snapshot of the
/// product at purchase time so later price edits never rewrite history).
class GroceryOrderItem {
  const GroceryOrderItem({
    required this.productId,
    required this.name,
    required this.qty,
    required this.unitPrice,
  });

  final String productId;
  final String name;
  final int qty;
  final double unitPrice;

  double get total => unitPrice * qty;

  factory GroceryOrderItem.fromMap(Map<String, dynamic> map) =>
      GroceryOrderItem(
        productId: Json.str(map['product_id']),
        name: Json.str(map['name']),
        qty: Json.integer(map['qty'], 1),
        unitPrice: Json.dbl(map['unit_price']),
      );

  Map<String, dynamic> toMap() => <String, dynamic>{
        'product_id': productId,
        'name': name,
        'qty': qty,
        'unit_price': unitPrice,
      };
}

/// Everything `/checkout` hands to the repository.
class GroceryOrderDraft {
  const GroceryOrderDraft({
    required this.items,
    required this.subtotal,
    required this.deliveryFee,
    required this.serviceFee,
    required this.discount,
    required this.total,
    required this.address,
    required this.paymentMethod,
    this.couponCode,
    this.idempotencyKey,
    this.scheduledAt,
    this.slotLabel,
    this.notes,
      this.reference,
  });

  final List<GroceryOrderItem> items;
  final double subtotal;
  final double deliveryFee;
  final double serviceFee;
  final double discount;
  final double total;
  final GroceryAddress address;
  final String paymentMethod;
  final String? couponCode;
  final String? idempotencyKey;
  final DateTime? scheduledAt;
  final String? slotLabel;
  final String? notes;

  /// The short number a customer reads («K-0007»); the uuid stays the key.
  final String? reference;

  Map<String, dynamic> toMap() => <String, dynamic>{
        'items': items.map((GroceryOrderItem item) => item.toMap()).toList(),
        'subtotal': subtotal,
        'delivery_fee': deliveryFee,
        'service_fee': serviceFee,
        'discount': discount,
        'total': total,
        'address': address.toMap(),
        'payment_method': paymentMethod,
        'coupon_code': couponCode,
        'idempotency_key': idempotencyKey,
        'scheduled_at': scheduledAt?.toUtc().toIso8601String(),
        'slot_label': slotLabel,
        'notes': notes,
        'status': GroceryOrderStatus.pending.wire,
      };
}

class GroceryOrder {
  const GroceryOrder({
    required this.id,
    required this.userId,
    required this.status,
    required this.total,
    required this.items,
    required this.address,
    required this.paymentMethod,
    this.createdAt,
    this.slotLabel,
    this.notes,
    this.reference,
    this.subtotal = 0,
    this.deliveryFee = 0,
    this.serviceFee = 0,
    this.discount = 0,
  });

  /// The four numbers the server computed and wrote on the order. They were in
  /// the table and not in this model, so every screen that wanted a split could
  /// not have one — the same defect as a value the panel cannot edit, one layer
  /// down.
  final double subtotal;
  final double deliveryFee;
  final double serviceFee;
  final double discount;

  final String id;
  final String userId;
  final GroceryOrderStatus status;
  final double total;
  final List<GroceryOrderItem> items;
  final GroceryAddress address;
  final String paymentMethod;
  final DateTime? createdAt;
  final String? slotLabel;
  final String? notes;

  /// The short number a customer reads («K-0007»); the uuid stays the key.
  final String? reference;

  factory GroceryOrder.fromMap(Map<String, dynamic> map) => GroceryOrder(
        id: Json.str(map['id']),
        userId: Json.str(map['user_id']),
        status: groceryStatusFrom(Json.str(map['status'])),
        total: Json.dbl(map['total']),
        items: Json.maps(map['items']).map(GroceryOrderItem.fromMap).toList(),
        address: GroceryAddress.fromMap(Json.map(map['address'])),
        paymentMethod: Json.str(map['payment_method'], 'cash'),
        createdAt: Json.dateOrNull(map['created_at']),
        slotLabel: Json.strOrNull(map['slot_label']),
        notes: Json.strOrNull(map['notes']),
        reference: Json.strOrNull(map['reference']),
        subtotal: Json.dbl(map['subtotal']),
        deliveryFee: Json.dbl(map['delivery_fee']),
        serviceFee: Json.dbl(map['service_fee']),
        discount: Json.dbl(map['discount']),
      );
}
