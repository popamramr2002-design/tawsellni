import 'dart:convert';

import 'product_model.dart';

/// One cart row: a whole [GroceryProduct] snapshot plus its quantity.
///
/// The product is copied, not referenced, so a price edited by the admin after
/// the item entered the cart does not silently change the pending total; the
/// snapshot is also what makes local persistence possible.
class GroceryCartLine {
  const GroceryCartLine({required this.product, required this.qty});

  final GroceryProduct product;
  final int qty;

  double get total => product.price * qty;

  GroceryCartLine copyWith({int? qty}) =>
      GroceryCartLine(product: product, qty: qty ?? this.qty);

  Map<String, dynamic> toMap() => <String, dynamic>{
        'product': product.toMap(),
        'qty': qty,
      };

  factory GroceryCartLine.fromMap(Map<String, dynamic> map) => GroceryCartLine(
        product: GroceryProduct.fromMap(
          Map<String, dynamic>.from(map['product'] as Map? ?? const <String, dynamic>{}),
        ),
        qty: (map['qty'] as num?)?.toInt() ?? 1,
      );
}

/// Fallback only. طازة charges the delivery fee the admin sets per region in
/// `app_settings.market_zones`; this amount applies when no region is
/// configured, and `place_grocery_order` in the database applies the same rule.
const double groceryDeliveryFee = 15;

/// Fallback only. The platform service fee is the «طازة» entry of
/// `app_settings.service_fees` (`ServiceFees.forService('grocery')`); this
/// amount applies only before that row is saved.
const double groceryServiceFee = 3;

/// The cart itself. Immutable: every mutation returns a new instance so
/// Riverpod can diff it and the persistence layer always sees a final value.
class GroceryCart {
  const GroceryCart({this.lines = const <String, GroceryCartLine>{}});

  final Map<String, GroceryCartLine> lines;

  bool get isEmpty => lines.isEmpty;
  bool get isNotEmpty => lines.isNotEmpty;

  int get itemCount => lines.values.fold<int>(0, (int sum, GroceryCartLine line) => sum + line.qty);

  double get subtotal =>
      lines.values.fold<double>(0, (double sum, GroceryCartLine line) => sum + line.total);

  List<GroceryCartLine> get items => lines.values.toList(growable: false);

  int qtyOf(String productId) => lines[productId]?.qty ?? 0;

  GroceryCart add(GroceryProduct product, {int qty = 1}) {
    if (qty <= 0 || !product.available) return this;
    final int ceiling = product.maxQuantity;
    if (ceiling <= 0) return this;
    final GroceryCartLine? existing = lines[product.id];
    final int nextQty = ((existing?.qty ?? 0) + qty).clamp(1, ceiling).toInt();
    return _with(product.id, GroceryCartLine(product: product, qty: nextQty));
  }

  GroceryCart setQty(String productId, int qty) {
    final GroceryCartLine? existing = lines[productId];
    if (existing == null) return this;
    if (qty <= 0) {
      return GroceryCart(
        lines: Map<String, GroceryCartLine>.of(lines)..remove(productId),
      );
    }
    final int clamped =
        qty.clamp(1, existing.product.maxQuantity <= 0 ? 99 : existing.product.maxQuantity).toInt();
    return _with(productId, existing.copyWith(qty: clamped));
  }

  GroceryCart remove(String productId) => setQty(productId, 0);

  GroceryCart clear() => const GroceryCart();

  GroceryCart _with(String productId, GroceryCartLine line) => GroceryCart(
        lines: Map<String, GroceryCartLine>.of(lines)..[productId] = line,
      );

  /// JSON string stored in SharedPreferences. Whole products, so a cold start
  /// can rebuild the cart before any request completes.
  String encode() => jsonEncode(items.map((GroceryCartLine line) => line.toMap()).toList());

  /// Never throws. Anything that is not a JSON list yields `null`; a single
  /// malformed or outdated line is skipped so it cannot discard the rest of
  /// the cart.
  static GroceryCart? decode(String raw) {
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      return null;
    }
    if (decoded is! List) return null;
    final Map<String, GroceryCartLine> lines = <String, GroceryCartLine>{};
    for (final Object? entry in decoded) {
      if (entry is! Map) continue;
      try {
        final GroceryCartLine line =
            GroceryCartLine.fromMap(Map<String, dynamic>.from(entry));
        if (line.product.id.isEmpty || line.qty <= 0) continue;
        lines[line.product.id] = line;
      } catch (_) {
        // Skip only the line that does not parse.
      }
    }
    return GroceryCart(lines: lines);
  }
}

/// The money block shared by `/cart` and `/checkout`.
class GroceryTotals {
  const GroceryTotals({
    required this.subtotal,
    required this.discount,
    this.deliveryFee = groceryDeliveryFee,
    this.serviceFee = groceryServiceFee,
    this.pricingFailed = false,
  });

  final double subtotal;
  final double discount;
  final double deliveryFee;
  final double serviceFee;

  /// The server could not price this delivery. The fee shown is the region's,
  /// and the cart says so instead of presenting it as the price.
  final bool pricingFailed;

  double get payableSubtotal => (subtotal - discount).clamp(0, subtotal).toDouble();

  /// An empty cart pays nothing: delivery and service only exist once there is
  /// something to deliver.
  double get total => isEmpty ? 0 : payableSubtotal + deliveryFee + serviceFee;

  bool get isEmpty => subtotal <= 0;

  factory GroceryTotals.of(
    GroceryCart cart, {
    double discount = 0,
    double? deliveryFee,
    double? serviceFee,
    bool pricingFailed = false,
  }) =>
      GroceryTotals(
        subtotal: cart.subtotal,
        discount: discount.clamp(0, cart.subtotal).toDouble(),
        deliveryFee: deliveryFee ?? groceryDeliveryFee,
        serviceFee: serviceFee ?? groceryServiceFee,
        pricingFailed: pricingFailed,
      );
}
