import 'dart:async';

import '../domain/entities/cart_model.dart';
import '../domain/entities/coupon_model.dart';
import '../domain/entities/grocery_order_model.dart';
import '../domain/entities/product_model.dart';
import 'grocery_repository.dart';
import '../../../core/format/numbers.dart';

/// In-memory grocery backend used when the app has no Supabase project (and by
/// every widget test). Seeded with the six aisles and twenty products from
/// migration 0035 plus two past orders, and it answers promo codes from
/// its own demo catalogue, so a demo run answers a code without a project.
class DemoGroceryRepository implements GroceryRepository {
  DemoGroceryRepository() : _orders = List<GroceryOrder>.of(_seedOrders);

  final List<GroceryOrder> _orders;
  int _sequence = 0;

  /// Mirrors `idempotency_keys` (0045): a retried submit returns the original
  /// order instead of creating a second one.
  final Map<String, GroceryOrder> _idempotency = <String, GroceryOrder>{};

  /// Emits every status change so [watchOrder] behaves like the realtime
  /// channel the Supabase implementation subscribes to.
  final StreamController<GroceryOrder> _orderUpdates =
      StreamController<GroceryOrder>.broadcast();

  static const List<GroceryCategory> demoCategories = <GroceryCategory>[
    GroceryCategory(
        id: 'gc-fresh',
        name: 'خضار وفواكه',
        slug: 'fresh',
        icon: 'eco',
        sortOrder: 1),
    GroceryCategory(
        id: 'gc-dairy',
        name: 'ألبان وبيض',
        slug: 'dairy',
        icon: 'egg',
        sortOrder: 2),
    GroceryCategory(
        id: 'gc-bakery',
        name: 'مخبوزات',
        slug: 'bakery',
        icon: 'bakery_dining',
        sortOrder: 3),
    GroceryCategory(
        id: 'gc-drinks',
        name: 'مشروبات',
        slug: 'drinks',
        icon: 'local_drink',
        sortOrder: 4),
    GroceryCategory(
        id: 'gc-cleaning',
        name: 'منظفات',
        slug: 'cleaning',
        icon: 'cleaning_services',
        sortOrder: 5),
    GroceryCategory(
        id: 'gc-pantry',
        name: 'بقالة جافة',
        slug: 'pantry',
        icon: 'rice_bowl',
        sortOrder: 6),
  ];

  static const List<GroceryProduct> demoProducts = <GroceryProduct>[
    GroceryProduct(
        id: 'gp-tomato',
        categoryId: 'gc-fresh',
        name: 'طماطم بلدي',
        description: 'طازجة يوميًا من السوق',
        price: 18.5,
        unit: 'كيلو',
        stock: 60,
        categoryName: 'خضار وفواكه'),
    GroceryProduct(
        id: 'gp-cucumber',
        categoryId: 'gc-fresh',
        name: 'خيار',
        description: 'خيار بلدي صغير الحجم',
        price: 16,
        unit: 'كيلو',
        stock: 50,
        categoryName: 'خضار وفواكه'),
    GroceryProduct(
        id: 'gp-potato',
        categoryId: 'gc-fresh',
        name: 'بطاطس',
        description: 'بطاطس مصرية للتحمير',
        price: 14,
        unit: 'كيلو',
        stock: 80,
        categoryName: 'خضار وفواكه'),
    GroceryProduct(
        id: 'gp-onion',
        categoryId: 'gc-fresh',
        name: 'بصل',
        description: 'بصل أحمر',
        price: 12,
        unit: 'كيلو',
        stock: 70,
        categoryName: 'خضار وفواكه'),
    GroceryProduct(
        id: 'gp-milk',
        categoryId: 'gc-dairy',
        name: 'لبن طازج',
        description: 'لبن كامل الدسم',
        price: 22,
        unit: 'لتر',
        stock: 40,
        categoryName: 'ألبان وبيض'),
    GroceryProduct(
        id: 'gp-white-cheese',
        categoryId: 'gc-dairy',
        name: 'جبنة بيضاء',
        description: 'جبنة بيضاء مالحة',
        price: 65,
        unit: 'علبة',
        stock: 25,
        categoryName: 'ألبان وبيض'),
    GroceryProduct(
        id: 'gp-eggs',
        categoryId: 'gc-dairy',
        name: 'بيض',
        description: 'طبق ٣٠ بيضة',
        price: 78,
        unit: 'طبق',
        stock: 35,
        categoryName: 'ألبان وبيض'),
    GroceryProduct(
        id: 'gp-butter',
        categoryId: 'gc-dairy',
        name: 'زبدة',
        description: 'زبدة طبيعية',
        price: 95,
        unit: 'علبة',
        stock: 15,
        categoryName: 'ألبان وبيض'),
    GroceryProduct(
        id: 'gp-baladi-bread',
        categoryId: 'gc-bakery',
        name: 'عيش بلدي',
        description: 'عيش بلدي طازج',
        price: 10,
        unit: 'رغيف',
        stock: 100,
        categoryName: 'مخبوزات'),
    GroceryProduct(
        id: 'gp-toast',
        categoryId: 'gc-bakery',
        name: 'توست',
        description: 'توست أبيض كبير',
        price: 28,
        unit: 'كيس',
        stock: 45,
        categoryName: 'مخبوزات'),
    GroceryProduct(
        id: 'gp-croissant',
        categoryId: 'gc-bakery',
        name: 'كرواسون',
        description: 'كرواسون بالزبدة',
        price: 12,
        unit: 'قطعة',
        stock: 30,
        categoryName: 'مخبوزات'),
    GroceryProduct(
        id: 'gp-water',
        categoryId: 'gc-drinks',
        name: 'مياه معدنية',
        description: 'زجاجة ١.٥ لتر',
        price: 7,
        unit: 'زجاجة',
        stock: 200,
        categoryName: 'مشروبات'),
    GroceryProduct(
        id: 'gp-orange-juice',
        categoryId: 'gc-drinks',
        name: 'عصير برتقال',
        description: 'عصير طبيعي بدون سكر',
        price: 25,
        unit: 'لتر',
        stock: 40,
        categoryName: 'مشروبات'),
    GroceryProduct(
        id: 'gp-iced-tea',
        categoryId: 'gc-drinks',
        name: 'شاي مثلج',
        description: 'شاي مثلج بالليمون',
        price: 18,
        unit: 'علبة',
        stock: 50,
        categoryName: 'مشروبات'),
    GroceryProduct(
        id: 'gp-dish-soap',
        categoryId: 'gc-cleaning',
        name: 'صابون سائل',
        description: 'صابون أطباق برائحة الليمون',
        price: 42,
        unit: 'زجاجة',
        stock: 35,
        categoryName: 'منظفات'),
    GroceryProduct(
        id: 'gp-bleach',
        categoryId: 'gc-cleaning',
        name: 'كلور',
        description: 'مطهر كلور مخفف',
        price: 19,
        unit: 'زجاجة',
        stock: 40,
        categoryName: 'منظفات'),
    GroceryProduct(
        id: 'gp-tissues',
        categoryId: 'gc-cleaning',
        name: 'مناديل مطبخ',
        description: 'بكرة مناديل مزدوجة',
        price: 32,
        unit: 'كيس',
        stock: 55,
        categoryName: 'منظفات'),
    GroceryProduct(
        id: 'gp-rice',
        categoryId: 'gc-pantry',
        name: 'أرز مصري',
        description: 'أرز حبة قصيرة',
        price: 34,
        unit: 'كيلو',
        stock: 90,
        categoryName: 'بقالة جافة'),
    GroceryProduct(
        id: 'gp-oil',
        categoryId: 'gc-pantry',
        name: 'زيت عباد الشمس',
        description: 'زيت طبخ ١ لتر',
        price: 72,
        unit: 'لتر',
        stock: 60,
        categoryName: 'بقالة جافة'),
    GroceryProduct(
        id: 'gp-sugar',
        categoryId: 'gc-pantry',
        name: 'سكر',
        description: 'سكر أبيض معبأ',
        price: 31,
        unit: 'كيلو',
        stock: 80,
        categoryName: 'بقالة جافة'),
  ];

  static const List<GroceryAddress> demoAddresses = <GroceryAddress>[
    GroceryAddress(
        id: 'addr-home',
        label: 'المنزل',
        details: '١٢ شارع ٩، المعادي، القاهرة',
        isDefault: true),
    GroceryAddress(
        id: 'addr-work',
        label: 'العمل',
        details: '٥ شارع مصطفى النحاس، مدينة نصر، القاهرة'),
    GroceryAddress(
        id: 'addr-family',
        label: 'بيت العائلة',
        details: '٣ شارع التحرير، الدقي، الجيزة'),
  ];

  static final List<GroceryOrder> _seedOrders = <GroceryOrder>[
    GroceryOrder(
      id: 'go-demo-1',
      userId: 'demo-rider',
      status: GroceryOrderStatus.delivered,
      total: 96.5,
      items: const <GroceryOrderItem>[
        GroceryOrderItem(
            productId: 'gp-tomato',
            name: 'طماطم بلدي',
            qty: 2,
            unitPrice: 18.5),
        GroceryOrderItem(
            productId: 'gp-baladi-bread',
            name: 'عيش بلدي',
            qty: 5,
            unitPrice: 10),
        GroceryOrderItem(
            productId: 'gp-milk', name: 'لبن طازج', qty: 1, unitPrice: 22),
      ],
      address: demoAddresses.first,
      paymentMethod: 'cash',
      createdAt: DateTime(2026, 11, 14, 18, 30),
      slotLabel: 'في نفس اليوم',
    ),
    GroceryOrder(
      id: 'go-demo-2',
      userId: 'demo-rider',
      status: GroceryOrderStatus.cancelled,
      total: 82,
      items: const <GroceryOrderItem>[
        GroceryOrderItem(
            productId: 'gp-rice', name: 'أرز مصري', qty: 1, unitPrice: 34),
        GroceryOrderItem(
            productId: 'gp-sugar', name: 'سكر', qty: 1, unitPrice: 31),
      ],
      address: demoAddresses[1],
      paymentMethod: 'wallet',
      createdAt: DateTime(2026, 10, 29, 11, 5),
      slotLabel: 'في نفس اليوم',
    ),
  ];

  @override
  Future<List<GroceryCategory>> categories() async =>
      List<GroceryCategory>.unmodifiable(demoCategories);

  @override
  Future<List<GroceryProduct>> products({String? categoryId}) async {
    return demoProducts
        .where((GroceryProduct product) => product.active)
        .where((GroceryProduct product) =>
            categoryId == null || product.categoryId == categoryId)
        .toList(growable: false);
  }

  @override
  Future<List<GroceryProduct>> search(String query) async {
    final String needle = query.trim();
    if (needle.isEmpty) return products();
    return demoProducts
        .where((GroceryProduct product) =>
            product.active &&
            (product.name.contains(needle) ||
                (product.description ?? '').contains(needle) ||
                product.categoryName.contains(needle)))
        .toList(growable: false);
  }

  @override
  Future<GroceryProduct?> productById(String id) async {
    for (final GroceryProduct product in demoProducts) {
      if (product.id == id && product.active) return product;
    }
    return null;
  }

  /// Offline mirror of `validate_promo` (DEBT-017): same minimum-order rule,
  /// same `greatest(amount_off, percent)` arithmetic, same Arabic reasons — so a
  /// demo run and a real project answer a code the same way. Expiry, usage limit
  /// and `applicable_to` need the database and are only enforced there.
  @override
  Future<Coupon> validateCoupon(
    String code, {
    required double subtotal,
    String service = 'grocery',
  }) async {
    final String needle = code.trim().toUpperCase();
    Coupon? match;
    for (final Coupon coupon in localPromoCodes) {
      if (coupon.code == needle && coupon.active) {
        match = coupon;
        break;
      }
    }
    if (match == null) throw const GroceryException('الكود غير صحيح');
    if (subtotal < match.minSubtotal) {
      throw GroceryException(
        'الحد الأدنى للطلب ${match.minSubtotal.fmt(0)} جنيه',
      );
    }
    final double percent = subtotal * match.percentOff / 100;
    final double best = percent > match.amountOff ? percent : match.amountOff;
    final double rounded = (best * 100).round() / 100;
    return Coupon.quoted(
      code: match.code,
      discount: rounded > subtotal ? subtotal : rounded,
    );
  }

  @override
  Future<GroceryOrder> placeOrder(GroceryOrderDraft draft) async {
    validateDraft(draft);
    if (draft.idempotencyKey != null &&
        _idempotency.containsKey(draft.idempotencyKey)) {
      return _idempotency[draft.idempotencyKey]!;
    }
    _sequence += 1;
    // Re-price from the demo catalogue, ignoring client-supplied prices.
    double subtotal = 0;
    for (final GroceryOrderItem item in draft.items) {
      GroceryProduct? product;
      for (final GroceryProduct candidate in demoProducts) {
        if (candidate.id == item.productId) {
          product = candidate;
          break;
        }
      }
      subtotal += (product?.price ?? item.unitPrice) * item.qty;
    }
    double discount = 0;
    if (draft.couponCode != null && draft.couponCode!.trim().isNotEmpty) {
      final Coupon coupon =
          await validateCoupon(draft.couponCode!, subtotal: subtotal);
      discount = coupon.discountFor(subtotal);
    }
    const double deliveryFee = groceryDeliveryFee;
    const double serviceFee = groceryServiceFee;
    final double total = subtotal + deliveryFee + serviceFee - discount;
    final GroceryOrder order = GroceryOrder(
      id: 'go-demo-new-$_sequence',
      userId: 'demo-rider',
      status: GroceryOrderStatus.pending,
      total: total,
      items: draft.items,
      address: draft.address,
      paymentMethod: draft.paymentMethod,
      createdAt: DateTime.now(),
      slotLabel: draft.slotLabel,
      notes: draft.notes,
    );
    _orders.insert(0, order);
    _orderUpdates.add(order);
    if (draft.idempotencyKey != null) {
      _idempotency[draft.idempotencyKey!] = order;
    }
    return order;
  }

  @override
  Future<List<GroceryOrder>> orders() async =>
      List<GroceryOrder>.unmodifiable(_orders);

  @override
  Stream<GroceryOrder?> watchOrder(String id) async* {
    yield _find(id);
    yield* _orderUpdates.stream.where((GroceryOrder order) => order.id == id);
  }

  @override
  Future<GroceryOrder?> orderById(String id) async => _find(id);

  /// Demo/test hook: moves an order forward and notifies [watchOrder] listeners
  /// (the backend equivalent is an admin update to `grocery_orders.status`).
  void advanceOrder(String id, GroceryOrderStatus status) {
    final int index =
        _orders.indexWhere((GroceryOrder order) => order.id == id);
    if (index < 0) return;
    final GroceryOrder current = _orders[index];
    final GroceryOrder next = GroceryOrder(
      id: current.id,
      userId: current.userId,
      status: status,
      total: current.total,
      items: current.items,
      address: current.address,
      paymentMethod: current.paymentMethod,
      createdAt: current.createdAt,
      slotLabel: current.slotLabel,
      notes: current.notes,
    );
    _orders[index] = next;
    _orderUpdates.add(next);
  }

  GroceryOrder? _find(String id) {
    for (final GroceryOrder order in _orders) {
      if (order.id == id) return order;
    }
    return null;
  }
}

/// The demo catalogue: what `DemoGroceryRepository` answers from when there is
/// no project. The real repository never reads it (DEBT-017 closed) — it calls
/// `validate_promo` so admin-created codes, expiry and usage limits all apply.
const List<Coupon> localPromoCodes = <Coupon>[
  Coupon(code: 'TAWSEL10', percentOff: 10, minSubtotal: 100),
  Coupon(code: 'SAVE25', amountOff: 25, minSubtotal: 150),
  Coupon(code: 'WELCOME15', amountOff: 15, minSubtotal: 50),
];
