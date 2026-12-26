import '../../../../core/utils/json_utils.dart';

class MarketCategory {
  const MarketCategory({
    required this.id,
    required this.name,
    required this.slug,
    this.icon = 'shopping_basket',
    this.sortOrder = 0,
  });

  final String id;
  final String name;
  final String slug;
  final String icon;
  final int sortOrder;

  factory MarketCategory.fromMap(Map<String, dynamic> map) => MarketCategory(
        id: Json.str(map['id']),
        name: Json.str(map['name']),
        slug: Json.str(map['slug']),
        icon: Json.str(map['icon'], 'shopping_basket'),
        sortOrder: Json.integer(map['sort_order']),
      );

  Map<String, dynamic> toMap() => <String, dynamic>{
        'name': name,
        'slug': slug,
        'icon': icon,
        'sort_order': sortOrder,
      };
}

class MarketProduct {
  const MarketProduct({
    required this.id,
    required this.categoryId,
    required this.name,
    required this.price,
    this.imageUrl,
    this.description,
    this.unit = 'كيلو',
    this.discount = 0,
    this.stock = 0,
    this.active = true,
    this.categoryName = '',
  });

  final String id;
  final String categoryId;
  final String name;
  final double price;
  final String? imageUrl;

  /// Optional admin-written blurb shown under the product name.
  final String? description;
  final String unit;
  final double discount;
  final int stock;
  final bool active;
  final String categoryName;

  bool get available => active && stock > 0;
  double get finalPrice => discount > 0 ? price * (1 - discount / 100) : price;

  factory MarketProduct.fromMap(Map<String, dynamic> map) => MarketProduct(
        id: Json.str(map['id']),
        categoryId: Json.str(map['category_id']),
        name: Json.str(map['name']),
        price: Json.dbl(map['price']),
        imageUrl: Json.strOrNull(map['image_url']),
        description: Json.strOrNull(map['description']),
        unit: Json.str(map['unit'], 'كيلو'),
        discount: Json.dbl(map['discount']),
        stock: Json.integer(map['stock']),
        active: Json.boolean(map['active'], true),
        categoryName: Json.str(Json.map(map['market_categories'])['name']),
      );

  Map<String, dynamic> toMap() => <String, dynamic>{
        'category_id': categoryId,
        'name': name,
        'image_url': imageUrl,
        'description': description,
        'price': price,
        'unit': unit,
        'discount': discount,
        'stock': stock,
        'active': active,
      };
}

class CartLine {
  const CartLine({required this.product, this.qty = 1});

  final MarketProduct product;
  final int qty;

  double get total => product.finalPrice * qty;

  CartLine copyWith({int? qty}) => CartLine(product: product, qty: qty ?? this.qty);

  /// Quantity shown/edited in the cart is always in whole units or half kilos.
  static const double step = 1;
}

class MarketCart {
  const MarketCart({this.lines = const <String, CartLine>{}});

  final Map<String, CartLine> lines;

  bool get isEmpty => lines.isEmpty;
  int get count => lines.values.fold<int>(0, (sum, line) => sum + line.qty);
  double get subtotal => lines.values.fold<double>(0, (sum, line) => sum + line.total);

  List<CartLine> get items => lines.values.toList(growable: false);

  int qtyOf(String productId) => lines[productId]?.qty ?? 0;

  MarketCart add(MarketProduct product, {int qty = 1}) {
    final CartLine? existing = lines[product.id];
    final Map<String, CartLine> next = Map<String, CartLine>.of(lines);
    if (existing == null) {
      next[product.id] = CartLine(product: product, qty: qty);
    } else {
      next[product.id] = existing.copyWith(qty: existing.qty + qty);
    }
    return MarketCart(lines: next);
  }

  MarketCart setQty(String productId, int qty) {
    final Map<String, CartLine> next = Map<String, CartLine>.of(lines);
    if (qty <= 0) {
      next.remove(productId);
    } else if (next[productId] != null) {
      next[productId] = next[productId]!.copyWith(qty: qty);
    }
    return MarketCart(lines: next);
  }

  MarketCart remove(String productId) => setQty(productId, 0);

  MarketCart clear() => const MarketCart();
}

enum MarketOrderStatus { pending, confirmed, preparing, onTheWay, delivered, cancelled }

extension MarketOrderStatusX on MarketOrderStatus {
  String get label => switch (this) {
        MarketOrderStatus.pending => 'قيد المراجعة',
        MarketOrderStatus.confirmed => 'تم التأكيد',
        MarketOrderStatus.preparing => 'جاري التجهيز',
        MarketOrderStatus.onTheWay => 'في الطريق',
        MarketOrderStatus.delivered => 'تم التسليم',
        MarketOrderStatus.cancelled => 'ملغي',
      };
}

class MarketOrder {
  const MarketOrder({
    required this.id,
    required this.userId,
    required this.subtotal,
    required this.deliveryFee,
    required this.total,
    this.requestId,
    this.status = MarketOrderStatus.pending,
    this.items = const <MarketOrderItem>[],
    this.createdAt,
    this.promoCode,
    this.discountAmount = 0,
    this.reference,
  });

  /// The short number a customer reads («K-0007»). Null on a row written before
  /// the column existed, and the receipt says so rather than printing a uuid.
  final String? reference;

  final String id;
  final String userId;
  final double subtotal;
  final double deliveryFee;
  final double total;
  final String? requestId;
  final MarketOrderStatus status;
  final List<MarketOrderItem> items;
  final DateTime? createdAt;
  final String? promoCode;
  final double discountAmount;

  factory MarketOrder.fromMap(Map<String, dynamic> map) => MarketOrder(
        id: Json.str(map['id']),
        userId: Json.str(map['user_id']),
        subtotal: Json.dbl(map['subtotal']),
        deliveryFee: Json.dbl(map['delivery_fee']),
        total: Json.dbl(map['total']),
        requestId: Json.strOrNull(map['request_id']),
        status: MarketOrderStatus.values.firstWhere(
          (MarketOrderStatus s) => s.name == _statusName(Json.str(map['status'])),
          orElse: () => MarketOrderStatus.pending,
        ),
        items: Json.maps(map['market_order_items']).map(MarketOrderItem.fromMap).toList(),
        createdAt: Json.dateOrNull(map['created_at']),
        promoCode: Json.strOrNull(map['promo_code']),
        discountAmount: Json.dbl(map['discount_amount']),
        reference: Json.strOrNull(map['reference']),
      );

  static String _statusName(String raw) => switch (raw) {
        'on_the_way' => 'onTheWay',
        _ => raw,
      };
}

class MarketOrderItem {
  const MarketOrderItem({
    required this.id,
    required this.productId,
    required this.name,
    required this.qty,
    required this.unitPrice,
  });

  final String id;
  final String productId;
  final String name;
  final int qty;
  final double unitPrice;

  double get total => unitPrice * qty;

  factory MarketOrderItem.fromMap(Map<String, dynamic> map) => MarketOrderItem(
        id: Json.str(map['id']),
        productId: Json.str(map['product_id']),
        name: Json.str(map['name_snapshot']),
        qty: Json.integer(map['qty'], 1),
        unitPrice: Json.dbl(map['unit_price']),
      );
}
