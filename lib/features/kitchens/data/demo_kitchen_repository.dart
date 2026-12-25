import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../../core/l10n/app_ar_strings.dart';
import '../domain/entities/kitchen_models.dart';
import 'kitchen_repository.dart';

/// In-memory kitchens, used when the app runs without a backend (demo mode and
/// widget tests). The names come from the generated string map, so this file
/// holds no user-facing text of its own.
class DemoKitchenRepository implements KitchenRepository {
  DemoKitchenRepository();

  static String _s(String key, String fallback) => kArabicStrings[key] ?? fallback;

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
  }) =>
      KitchenDish(
        id: id,
        kitchenId: kitchenId,
        name: _s(nameKey, nameKey),
        description: descriptionKey == null ? null : _s(descriptionKey, descriptionKey),
        section: sectionKey.isEmpty ? '' : _s(sectionKey, sectionKey),
        price: price,
        available: available,
        sortOrder: sortOrder,
      );

  static final List<KitchenDish> _dishes = <KitchenDish>[
    _dish('kitchen-umm-salma', 'dish-mahshi', 'kitchenDemoDish1', 95,
        sectionKey: 'kitchenDemoSectionMain', sortOrder: 1, descriptionKey: 'kitchenDemoDish1Desc'),
    _dish('kitchen-umm-salma', 'dish-kaware', 'kitchenDemoDish2', 110,
        sectionKey: 'kitchenDemoSectionMain', sortOrder: 2),
    _dish('kitchen-umm-salma', 'dish-molokhia', 'kitchenDemoDish3', 70,
        sectionKey: 'kitchenDemoSectionMain', sortOrder: 3),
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
  Future<List<Kitchen>> kitchens({String? area}) async {
    if (area == null || area.isEmpty) return List<Kitchen>.unmodifiable(_kitchens);
    return _kitchens.where((Kitchen k) => k.area == area).toList(growable: false);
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

  /// The same three the admin list ships with (20270138's seed), so a demo dish
  /// and a live dish are sold the same way.
  ///
  /// Read through the ARB rather than written here: this file holds no Arabic
  /// copy of its own (`test/i18n_hardcoded_guard_test.dart` freezes that count at
  /// zero), and the demo's words already live there under `kitchenDemo*`.
  /// Two sizes on the mahshi and one extra, so the demo shows what a live menu
  /// will show rather than an empty dish page.
  /// The same arithmetic the database does (20270218): 20% of the total,
  /// clamped to 20..200, and never more than the order.
  @override
  Future<double?> depositFor(double total) async {
    final double percent = total * 0.2;
    return percent.clamp(20, 200) > total ? total : percent.clamp(20, 200);
  }

  @override
  Future<Map<String, DishExtras>> dishExtras(String kitchenId) async => <String, DishExtras>{
        'dish-mahshi': DishExtras(
          sizes: <DishSize>[
            DishSize(
              id: 'size-mahshi-half',
              name: kArabicStrings['kitchenDemoUnit2']!,
              unit: kArabicStrings['kitchenDemoUnit2']!,
              price: 55,
              sortOrder: 1,
            ),
            DishSize(
              id: 'size-mahshi-kilo',
              name: kArabicStrings['kitchenDemoUnit1']!,
              unit: kArabicStrings['kitchenDemoUnit1']!,
              price: 95,
              sortOrder: 2,
            ),
          ],
          addons: <DishAddon>[
            DishAddon(
              id: 'addon-mahshi-extra',
              name: kArabicStrings['kitchenDemoAddonExtra']!,
              price: 10,
            ),
          ],
        ),
      };

  @override
  Future<List<String>> dishUnits() async => <String>[
        kArabicStrings['kitchenDemoUnit1']!,
        kArabicStrings['kitchenDemoUnit2']!,
        kArabicStrings['kitchenDemoUnit3']!,
      ];

  /// The same ten the migration seeds, so a demo dish and a live dish are filed
  /// the same way.
  @override
  Future<List<String>> dishSections() async => <String>[
        for (int i = 1; i <= 11; i++) kArabicStrings['kitchenDemoCat$i']!,
      ];

  @override
  Future<List<KitchenDish>> dishes(String kitchenId) async => _dishes
      .where((KitchenDish dish) => dish.kitchenId == kitchenId)
      .toList(growable: false);

  @override

  @override
  Future<String?> declarationText() async => null;

  @override
  Future<void> recordDeclaration(String applicationId) async {}
  @override
  Future<String> submitApplication(KitchenApplicationDraft draft) async {
    final String? problem = draft.firstProblem;
    if (problem != null) throw KitchenException(problem);
    return 'demo-application';
  }

  @override
  Future<KitchenOrder> placeOrder(KitchenOrderDraft draft) async {
    validateKitchenDraft(draft);
    final Kitchen? kitchen = await kitchenById(draft.kitchenId);
    if (kitchen == null) throw const KitchenException('kitchen_not_found');
    final double subtotal = draft.subtotal;
    if (subtotal < kitchen.minOrder) throw const KitchenException('below_min_order');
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
  Stream<KitchenOrder?> watchOrder(String id) => const Stream<KitchenOrder?>.empty();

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
      CookKitchen(id: kitchen.id, name: kitchen.name, area: kitchen.area, isOpen: kitchen.isOpen),
    ];
  }

  @override
  Future<List<KitchenOrder>> kitchenOrdersFor(String kitchenId) async => _cookOrders
      .where((KitchenOrder order) => order.kitchenId == kitchenId)
      .toList(growable: false);

  @override
  Future<String> setOrderStatus(String orderId, String status) async {
    final int index = _cookOrders.indexWhere((KitchenOrder order) => order.id == orderId);
    if (index < 0) throw const KitchenException('order_not_found');
    _cookOrders[index] = _cookOrders[index].copyWithStatus(kitchenOrderStatusFrom(status));
    return status;
  }

  @override
  Future<DateTime?> reviseReadyTime(String orderId, int prepMinutes) async =>
      DateTime.now().add(Duration(minutes: prepMinutes));

  @override
  Future<String> dispatchOrder(String orderId) async {
    final int index = _cookOrders.indexWhere((KitchenOrder order) => order.id == orderId);
    if (index < 0) throw const KitchenException('order_not_found');
    final KitchenOrder order = _cookOrders[index];
    if (order.status.isSettled || order.status == KitchenOrderStatus.dispatching) {
      throw const KitchenException('not_dispatchable');
    }
    _cookOrders[index] = order.copyWithStatus(KitchenOrderStatus.dispatching);
    return 'demo-request';
  }

  /// Demo starts with no kitchen; a preview can set it to show the other states.
  static KitchenOwnerStatus ownerStatus = const KitchenOwnerStatus(state: KitchenOwnerState.none);

  @override
  Future<KitchenOwnerStatus> myKitchenStatus() async => ownerStatus;

  @override
  Future<List<KitchenDish>> cookMenu(String kitchenId) async => dishes(kitchenId);

  @override
  Future<KitchenDish> saveDish(KitchenDishDraft draft) async {
    final String? problem = draft.firstProblem;
    if (problem != null) throw KitchenException(problem);
    final int index = _dishes.indexWhere((KitchenDish dish) => dish.id == draft.id);
    final KitchenDish dish = KitchenDish(
      id: draft.id ?? 'dish-${_dishes.length + 1}',
      kitchenId: draft.kitchenId,
      name: draft.name.trim(),
      description: draft.description.trim().isEmpty ? null : draft.description.trim(),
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
    final int index = _dishes.indexWhere((KitchenDish dish) => dish.id == dishId);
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

  /// Her week, in memory. Empty by default, which is the same state every
  /// existing kitchen is in: no schedule, so the open switch decides.
  static final Map<String, List<KitchenHoursDay>> _hours =
      <String, List<KitchenHoursDay>>{};

  /// The week lives on the class, not the instance, for the same reason the
  /// change requests do: the provider builds a fresh repository and a cook's
  /// schedule must survive that. A test that wants a clean week says so here.
  @visibleForTesting
  static void clearDemoHours() => _hours.clear();

  @override
  Future<void> setKitchenHours(String kitchenId, List<KitchenHoursDay> days) async {
    if (_kitchens.every((Kitchen kitchen) => kitchen.id != kitchenId)) {
      throw const KitchenException('kitchen_not_found');
    }
    _hours[kitchenId] = List<KitchenHoursDay>.unmodifiable(days);
  }

  @override
  Future<List<KitchenHoursDay>> kitchenHours(String kitchenId) async =>
      List<KitchenHoursDay>.unmodifiable(
          _hours[kitchenId] ?? const <KitchenHoursDay>[]);

  @override
  Future<void> setKitchenOpen(String kitchenId, bool open) async {
    final int index = _kitchens.indexWhere((Kitchen kitchen) => kitchen.id == kitchenId);
    if (index < 0) throw const KitchenException('kitchen_not_found');
    _kitchens[index] = _kitchens[index].copyWith(isOpen: open);
  }

  static final List<KitchenChangeRequest> _changeRequests = <KitchenChangeRequest>[];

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
    final int index = _changeRequests.indexWhere((KitchenChangeRequest r) => r.id == requestId);
    if (index < 0) throw const KitchenException('not_found');
    _changeRequests.removeAt(index);
  }

  @override
  Future<String> uploadKitchenPhoto(
    String kitchenId,
    Uint8List bytes,
    String extension,
    String contentType,
  ) async =>
      'https://demo.invalid/kitchens/$kitchenId/photo.$extension';
}
