import 'dart:typed_data';

import '../../../core/l10n/app_ar_strings.dart';
import '../domain/entities/kitchen_models.dart';
import 'kitchen_repository.dart';
import 'kitchen_repository.dart';

/// In-memory kitchens, used when the app runs without a backend (demo mode and
/// widget tests). The names come from the generated string map, so this file
/// holds no user-facing text of its own.
class DemoKitchenRepository implements KitchenRepository {
  DemoKitchenRepository();

  static String _s(String key, String fallback) =>
      kArabicStrings[key] ?? fallback;

  static Kitchen _kitchen({
    required String id,
    required String nameKey,
    required String descriptionKey,
    required double minOrder,
    required double deliveryFee,
    bool isOpen = true,
    int sortOrder = 0,
  }) =>
      Kitchen(
        id: id,
        name: _s(nameKey, nameKey),
        area: _s('kitchenDemoAreaFaisal', 'Faisal'),
        city: _s('kitchenDemoCityGiza', 'Giza'),
        description: _s(descriptionKey, descriptionKey),
        isOpen: isOpen,
        minOrder: minOrder,
        deliveryFee: deliveryFee,
        prepMinutes: 45,
        sortOrder: sortOrder,
      );

  static final List<Kitchen> _kitchens = <Kitchen>[
    _kitchen(
      id: 'kitchen-umm-salma',
      nameKey: 'kitchenDemoName1',
      descriptionKey: 'kitchenDemoDesc1',
      minOrder: 60,
      deliveryFee: 15,
      sortOrder: 1,
    ),
    _kitchen(
      id: 'kitchen-hanan',
      nameKey: 'kitchenDemoName2',
      descriptionKey: 'kitchenDemoDesc2',
      minOrder: 80,
      deliveryFee: 20,
      sortOrder: 2,
    ),
    _kitchen(
      id: 'kitchen-nour',
      nameKey: 'kitchenDemoName3',
      descriptionKey: 'kitchenDemoDesc3',
      minOrder: 50,
      deliveryFee: 15,
      isOpen: false,
      sortOrder: 3,
    ),
  ];

  static KitchenDish _dish(
    String kitchenId,
    String id,
    String nameKey,
    double price, {
    String sectionKey = '',
    bool available = true,
    int sortOrder = 0,
    String? descriptionKey,
    String unit = 'كيلو',
    String? parentId,
  }) =>
      KitchenDish(
        id: id,
        kitchenId: kitchenId,
        name: _s(nameKey, nameKey),
        description:
            descriptionKey == null ? null : _s(descriptionKey, descriptionKey),
        section: sectionKey.isEmpty ? '' : _s(sectionKey, sectionKey),
        unit: unit,
        parentId: parentId,
        price: price,
        available: available,
        sortOrder: sortOrder,
      );

  static final List<KitchenDish> _dishes = <KitchenDish>[
    _dish('kitchen-umm-salma', 'dish-mahshi', 'kitchenDemoDish1', 95,
        sectionKey: 'kitchenDemoSectionMain',
        sortOrder: 1,
        descriptionKey: 'kitchenDemoDish1Desc'),
    _dish('kitchen-umm-salma', 'dish-kaware', 'kitchenDemoDish2', 110,
        sectionKey: 'kitchenDemoSectionMain', sortOrder: 2),
    _dish('kitchen-umm-salma', 'dish-molokhia', 'kitchenDemoDish3', 70,
        sectionKey: 'kitchenDemoSectionMain', sortOrder: 3),
    // The same dish sold by the half and the quarter: two more rows, each with
    // its own unit and its own price, filed under the head dish. The customer
    // sees one dish with three units, not three dishes.
    _dish('kitchen-umm-salma', 'dish-molokhia-half', 'kitchenDemoDish3', 45,
        sectionKey: 'kitchenDemoSectionMain',
        unit: 'نص كيلو',
        parentId: 'dish-molokhia',
        sortOrder: 4),
    _dish('kitchen-umm-salma', 'dish-molokhia-quarter', 'kitchenDemoDish3', 25,
        sectionKey: 'kitchenDemoSectionMain',
        unit: 'ربع',
        parentId: 'dish-molokhia',
        sortOrder: 5),
    _dish('kitchen-umm-salma', 'dish-rice-pudding', 'kitchenDemoDish4', 35,
        sectionKey: 'kitchenDemoSectionSweet', sortOrder: 4),
    _dish('kitchen-umm-salma', 'dish-fattah', 'kitchenDemoDish5', 120,
        sectionKey: 'kitchenDemoSectionMain', sortOrder: 5, available: false),
    _dish('kitchen-hanan', 'dish-bamia', 'kitchenDemoDish6', 85,
        sectionKey: 'kitchenDemoSectionMain', sortOrder: 1),
    _dish('kitchen-hanan', 'dish-kofta', 'kitchenDemoDish7', 130,
        sectionKey: 'kitchenDemoSectionMain', sortOrder: 2),
    _dish('kitchen-nour', 'dish-lentil', 'kitchenDemoDish8', 40,
        sectionKey: 'kitchenDemoSectionMain', sortOrder: 1),
  ];

  @override
  Future<double?> depositFor(double total) async {
    // The demo shop uses the same shape the panel seeds: 20% clamped to 20..200.
    final double pct = total * 0.2;
    if (pct < 20) return 20;
    if (pct > 200) return 200;
    return pct;
  }

  @override
  Future<void> submitDepositProof({
    required String orderId,
    required Uint8List bytes,
    required String extension,
  }) async {
    // Nothing to upload against and nothing to confirm: the demo has no admin.
  }

  @override
  Future<List<Kitchen>> kitchens({String? area}) async {
    if (area == null || area.isEmpty)
      return List<Kitchen>.unmodifiable(_kitchens);
    return _kitchens
        .where((Kitchen k) => k.area == area)
        .toList(growable: false);
  }

  /// Demo kitchens have never been ordered from, so their rating is empty — the
  /// same state production is in until the first delivered order.
  @override
  Future<KitchenRating> rating(String kitchenId) async => KitchenRating.empty;

  @override
  Future<Kitchen?> kitchenById(String id) async {
    for (final Kitchen kitchen in _kitchens) {
      if (kitchen.id == id) return kitchen;
    }
    return null;
  }

  /// The admin's unit list, seeded with the five the migration seeds.
  static const List<String> demoUnits = <String>[
    'كيلو',
    'نص كيلو',
    'طبق',
    'قطعة',
    'صينية',
  ];

  @override
  Future<List<String>> dishUnits() async => demoUnits;

  @override
  Future<List<KitchenDish>> dishes(String kitchenId) async => _dishes
      .where((KitchenDish dish) => dish.kitchenId == kitchenId)
      .toList(growable: false);

  @override
  Future<String> submitApplication(KitchenApplicationDraft draft) async {
    final String? problem = draft.firstProblem;
    if (problem != null) throw KitchenException(problem);
    return 'demo-application';
  }
  /// Demo has no server, and the declaration's words are the server's: the form
  /// shows no declaration in demo rather than a sentence the app made up. A
  /// text invented here would be the one thing a legal record must never be.
  @override
  Future<String?> declarationText(String version) async => null;

  @override
  Future<void> recordDeclaration(String version, {String? applicationId}) async {}


  @override
  // Demo mode has no `dish_sections` table to read. The editor falls back to the
  // list the ARB carries, so the names stay in one place instead of being copied
  // into a repository.
  Future<List<String>> dishSections() async => const <String>[];

  @override
  Future<bool> cancelMyOrder(String orderId, {String? reason}) async {
    // The demo store has no server to lock anything: the order is closed in
    // memory and the customer keeps cash.
    return false;
  }

  @override
  Future<KitchenOrder> placeOrder(KitchenOrderDraft draft) async {
    validateKitchenDraft(draft);
    final Kitchen? kitchen = await kitchenById(draft.kitchenId);
    if (kitchen == null) throw const KitchenException('kitchen_not_found');
    final double subtotal = draft.subtotal;
    if (subtotal < kitchen.minOrder)
      throw const KitchenException('below_min_order');
    return KitchenOrder(
      id: 'demo-order',
      userId: 'demo-user',
      kitchenId: kitchen.id,
      status: KitchenOrderStatus.pending,
      subtotal: subtotal,
      deliveryFee: kitchen.deliveryFee,
      serviceFee: 0,
      discount: 0,
      total: subtotal + kitchen.deliveryFee,
      items: draft.items,
      address: draft.address,
      paymentMethod: draft.paymentMethod,
      createdAt: DateTime.now(),
      slotLabel: draft.slotLabel,
      notes: draft.notes,
    );
  }

  @override
  Future<List<KitchenOrder>> orders() async => const <KitchenOrder>[];

  @override
  Stream<KitchenOrder?> watchOrder(String id) =>
      const Stream<KitchenOrder?>.empty();

  @override
  Future<void> reportOrderFailure(String orderId, {String? note}) async {
    // The demo has no settlement behind it: reporting says so instead of
    // pretending money moved.
    throw const KitchenException('demo_no_settlement');
  }

  @override
  Future<KitchenOrder?> orderById(String id) async => null;

  // ── The cook's side, in memory ─────────────────────────────────────────────
  // Her kitchen is the first seeded one and her two orders reuse the seeded
  // dishes, so a demo build shows a real list without this file growing a second
  // set of strings to keep in sync with the ARB.

  static final List<KitchenOrder> _cookOrders = <KitchenOrder>[
    KitchenOrder(
      id: '4f2a91c8-1b7e-4f0a-9a3e-2d6c8b1f7a21',
      userId: 'demo-customer-1',
      kitchenId: 'kitchen-umm-salma',
      status: KitchenOrderStatus.pending,
      subtotal: 205,
      deliveryFee: 15,
      serviceFee: 3,
      total: 223,
      items: <KitchenOrderItem>[
        KitchenOrderItem(
          dishId: 'dish-mahshi',
          name: _s('kitchenDemoDish1', 'dish-mahshi'),
          qty: 1,
          unitPrice: 95,
        ),
        KitchenOrderItem(
          dishId: 'dish-kaware',
          name: _s('kitchenDemoDish2', 'dish-kaware'),
          qty: 1,
          unitPrice: 110,
        ),
      ],
      address: KitchenAddress(
        id: 'demo-address',
        label: '',
        details: _s('kitchenDemoAreaFaisal', 'Faisal'),
        isDefault: true,
      ),
      paymentMethod: 'cash',
      createdAt: DateTime.now().subtract(const Duration(minutes: 3)),
      customerName: _s('kitchenDemoCustomerName', 'Mona Ibrahim'),
    ),
    KitchenOrder(
      id: '8c51d0e2-77a4-4b19-8f3d-6a9e2b4c5d70',
      userId: 'demo-customer-2',
      kitchenId: 'kitchen-umm-salma',
      status: KitchenOrderStatus.preparing,
      subtotal: 70,
      deliveryFee: 15,
      serviceFee: 3,
      total: 88,
      items: <KitchenOrderItem>[
        KitchenOrderItem(
          dishId: 'dish-molokhia',
          name: _s('kitchenDemoDish3', 'dish-molokhia'),
          qty: 1,
          unitPrice: 70,
        ),
      ],
      address: KitchenAddress(
        id: 'demo-address',
        label: '',
        details: _s('kitchenDemoAreaFaisal', 'Faisal'),
        isDefault: true,
      ),
      paymentMethod: 'cash',
      createdAt: DateTime.now().subtract(const Duration(minutes: 21)),
    ),
  ];

  @override
  Future<List<CookKitchen>> myKitchens() async {
    final Kitchen kitchen = _kitchens.first;
    return <CookKitchen>[
      CookKitchen(
          id: kitchen.id,
          name: kitchen.name,
          area: kitchen.area,
          isOpen: kitchen.isOpen),
    ];
  }

  @override
  Future<List<KitchenOrder>> kitchenOrdersFor(String kitchenId) async =>
      _cookOrders
          .where((KitchenOrder order) => order.kitchenId == kitchenId)
          .toList(growable: false);

  @override
  Future<String> setOrderStatus(String orderId, String status) async {
    final int index =
        _cookOrders.indexWhere((KitchenOrder order) => order.id == orderId);
    if (index < 0) throw const KitchenException('order_not_found');
    _cookOrders[index] =
        _cookOrders[index].copyWithStatus(kitchenOrderStatusFrom(status));
    return status;
  }

  @override
  Future<String> dispatchOrder(String orderId) async {
    final int index =
        _cookOrders.indexWhere((KitchenOrder order) => order.id == orderId);
    if (index < 0) throw const KitchenException('order_not_found');
    final KitchenOrder order = _cookOrders[index];
    if (order.status.isSettled ||
        order.status == KitchenOrderStatus.dispatching) {
      throw const KitchenException('not_dispatchable');
    }
    _cookOrders[index] = order.copyWithStatus(KitchenOrderStatus.dispatching);
    return 'demo-request';
  }

  /// Demo starts with no kitchen; a preview can set it to show the other states.
  static KitchenOwnerStatus ownerStatus =
      const KitchenOwnerStatus(state: KitchenOwnerState.none);

  @override
  Future<KitchenOwnerStatus> myKitchenStatus() async => ownerStatus;

  @override
  Future<List<KitchenDish>> cookMenu(String kitchenId) async =>
      dishes(kitchenId);

  @override
  Future<KitchenDish> saveDish(KitchenDishDraft draft) async {
    final String? problem = draft.firstProblem;
    if (problem != null) throw KitchenException(problem);
    final int index =
        _dishes.indexWhere((KitchenDish dish) => dish.id == draft.id);
    final KitchenDish dish = KitchenDish(
      id: draft.id ?? 'dish-${_dishes.length + 1}',
      kitchenId: draft.kitchenId,
      name: draft.name.trim(),
      description:
          draft.description.trim().isEmpty ? null : draft.description.trim(),
      section: draft.section.trim(),
      price: draft.price,
      photoUrl: draft.photoUrl,
      available: draft.available,
      sortOrder: draft.sortOrder,
    );
    if (index < 0) {
      _dishes.add(dish);
    } else {
      _dishes[index] = dish;
    }
    return dish;
  }

  @override
  Future<void> deleteDish(String dishId) async {
    _dishes.removeWhere((KitchenDish dish) => dish.id == dishId);
  }

  @override
  Future<void> setDishAvailable(String dishId, bool available) async {
    final int index =
        _dishes.indexWhere((KitchenDish dish) => dish.id == dishId);
    if (index < 0) throw const KitchenException('dish_not_found');
    final KitchenDish dish = _dishes[index];
    _dishes[index] = KitchenDish(
      id: dish.id,
      kitchenId: dish.kitchenId,
      name: dish.name,
      description: dish.description,
      section: dish.section,
      price: dish.price,
      photoUrl: dish.photoUrl,
      available: available,
      sortOrder: dish.sortOrder,
    );
  }

  @override
  Future<void> setKitchenOpen(String kitchenId, bool open) async {
    final int index =
        _kitchens.indexWhere((Kitchen kitchen) => kitchen.id == kitchenId);
    if (index < 0) throw const KitchenException('kitchen_not_found');
    _kitchens[index] = _kitchens[index].copyWith(isOpen: open);
  }

  static final List<KitchenChangeRequest> _changeRequests =
      <KitchenChangeRequest>[];

  /// Her week, in memory. Seeded with six days the same and one different, which
  /// is what a real kitchen looks like — and with one overnight close, because
  /// the form has to survive 18:00 → 02:00 rather than refuse it.
  final Map<String, List<KitchenHours>> _hours = <String, List<KitchenHours>>{
    'kitchen-umm-salma': <KitchenHours>[
      for (int day = 0; day < 6; day++)
        if (day != 5)
          KitchenHours(
              weekday: day, opensMinutes: 10 * 60, closesMinutes: 23 * 60),
      const KitchenHours(
          weekday: 5, opensMinutes: 14 * 60, closesMinutes: 2 * 60),
    ],
  };

  @override
  Future<List<KitchenHours>> myKitchenHours(String kitchenId) async =>
      List<KitchenHours>.unmodifiable(
          _hours[kitchenId] ?? const <KitchenHours>[]);

  @override
  Future<int> saveKitchenHours(
      String kitchenId, List<KitchenHours> hours) async {
    _hours[kitchenId] = List<KitchenHours>.of(hours);
    return hours.length;
  }

  @override
  Future<List<KitchenChangeRequest>> myKitchenChangeRequests() async =>
      List<KitchenChangeRequest>.unmodifiable(_changeRequests.reversed);

  @override
  Future<KitchenChangeRequest> submitKitchenChange(
    String kitchenId,
    KitchenChangeDraft draft,
  ) async {
    final String? problem = draft.firstProblem;
    if (problem != null) throw KitchenException(problem);
    if (_changeRequests.any((KitchenChangeRequest r) => r.isPending)) {
      throw const KitchenException('already_pending');
    }
    final KitchenChangeRequest request = KitchenChangeRequest(
      id: 'change-${_changeRequests.length + 1}',
      kitchenId: kitchenId,
      status: KitchenChangeStatus.pending,
      payload: draft.toPayload(),
      submittedAt: DateTime.now(),
    );
    _changeRequests.add(request);
    return request;
  }

  @override
  Future<void> withdrawKitchenChange(String requestId) async {
    final int index = _changeRequests
        .indexWhere((KitchenChangeRequest r) => r.id == requestId);
    if (index < 0) throw const KitchenException('not_found');
    _changeRequests.removeAt(index);
  }

  @override
  Future<String> uploadKitchenPhoto(
    String kitchenId,
    Uint8List bytes,
    String extension,
    String contentType, {
    String ownerKind = 'kitchen',
    String? ownerId,
  }) async =>
      'https://demo.invalid/kitchens/$kitchenId/photo.$extension';
}
