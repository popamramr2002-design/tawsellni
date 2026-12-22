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

  @override
  Future<Kitchen?> kitchenById(String id) async {
    for (final Kitchen kitchen in _kitchens) {
      if (kitchen.id == id) return kitchen;
    }
    return null;
  }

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
}
