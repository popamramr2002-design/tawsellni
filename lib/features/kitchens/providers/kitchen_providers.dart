import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;
import 'package:uuid/uuid.dart';

import '../../../core/config/environment.dart';
import '../../../core/config/feature_flags.dart';
import '../../../core/network/bounded_read.dart';
import '../../../core/network/supabase_providers.dart';
import '../../../core/services/location_service.dart';
import '../../../core/utils/json_utils.dart' show Json;
import '../../../core/realtime/poll_fallback.dart';
import '../../auth/presentation/providers/auth_controller.dart';
import '../../grocery/data/cart_storage.dart';
import '../../grocery/domain/entities/coupon_model.dart';
import '../../grocery/domain/entities/grocery_order_model.dart';
import '../../grocery/providers/grocery_providers.dart';
import '../../profile/data/contact_phones_store.dart';
import '../data/demo_kitchen_repository.dart';
import '../data/kitchen_repository.dart';
import '../data/supabase_kitchen_repository.dart';
import '../domain/entities/kitchen_cart.dart';
import '../domain/entities/kitchen_filter.dart';
import '../domain/entities/kitchen_models.dart';

/// Demo when there is no project (or `DEMO_MODE`), Supabase otherwise — the same
/// switch the grocery flow makes, so one environment never runs half a backend.
final Provider<KitchenRepository> kitchenRepositoryProvider =
    Provider<KitchenRepository>((ref) {
  final client = ref.watch(supabaseClientProvider);
  if (!EnvironmentConfig.useBackend ||
      client == null ||
      ref.watch(demoModeProvider)) {
    return DemoKitchenRepository();
  }
  return SupabaseKitchenRepository(
    client: client,
    userId: ref.watch(currentUserProvider)?.id,
  );
});

/// The kitchens a customer can order from, optionally narrowed to one area.
///
/// Every customer read below is bounded: a request that never answers throws
/// [ReadTimedOut] after [kScreenReadTimeout] instead of leaving the screen in a
/// loading state that paints nothing and says nothing.
final FutureProviderFamily<List<Kitchen>, String?> kitchensProvider =
    FutureProvider.family<List<Kitchen>, String?>(
  (ref, String? area) => boundedRead(
    ref.watch(kitchenRepositoryProvider).kitchens(area: area),
    operation: 'kitchen_cards',
  ),
);

/// One kitchen, for its own page and for the cart header.
final FutureProviderFamily<Kitchen?, String> kitchenProvider =
    FutureProvider.family<Kitchen?, String>(
  (ref, String id) => boundedRead(
    ref.watch(kitchenRepositoryProvider).kitchenById(id),
    operation: 'kitchen_card',
  ),
);

/// The first few dishes of every kitchen on the storefront.
///
/// The list used to show a kitchen and nothing about its food, so a customer had
/// to open each one to find out whether there was anything she wanted. This is a
/// preview, not a menu: a strip of dishes per kitchen that scrolls sideways, and
/// a kitchen whose menu fails to load still draws its card.
final FutureProvider<Map<String, List<KitchenDish>>> kitchenPreviewsProvider =
    FutureProvider<Map<String, List<KitchenDish>>>((ref) async {
  final List<Kitchen> kitchens = await ref.watch(kitchensProvider(null).future);
  final KitchenRepository repo = ref.watch(kitchenRepositoryProvider);
  final Map<String, List<KitchenDish>> previews = <String, List<KitchenDish>>{};
  for (final Kitchen kitchen in kitchens.take(10)) {
    try {
      final List<KitchenDish> dishes = await repo.dishes(kitchen.id);
      if (dishes.isNotEmpty)
        previews[kitchen.id] = dishes.take(8).toList(growable: false);
    } catch (_) {
      // A menu that will not load must not take the kitchen off the list.
    }
  }
  return previews;
});

/// The kitchen's menu.
/// The kitchen's public rating, read separately from the card: a failure here
/// must not take the page down, and a zero is a real answer.
final FutureProviderFamily<KitchenRating, String> kitchenRatingProvider =
    FutureProvider.family<KitchenRating, String>(
  (ref, String id) => ref.watch(kitchenRepositoryProvider).rating(id),
);

/// The admin's unit list, read once for the dish form's dropdown. A failed read
/// is an empty list rather than an error: the field then shows no options and
/// the row still refuses a published dish with no unit, which is the rule that
/// matters.
final FutureProvider<List<String>> dishUnitsProvider = FutureProvider<List<String>>(
  (ref) async {
    try {
      return await ref.watch(kitchenRepositoryProvider).dishUnits();
    } catch (_) {
      return const <String>[];
    }
  },
);

/// The deposit on an order of this total, for the confirm step (20270218). Keyed
/// by the total so a change to the cart asks once for the new number.
final FutureProviderFamily<double?, double> kitchenDepositProvider =
    FutureProvider.family<double?, double>(
  (ref, double total) => ref.watch(kitchenRepositoryProvider).depositFor(total),
);

/// Sizes and extras for one kitchen's menu, keyed by dish id (20270215).
final FutureProviderFamily<Map<String, DishExtras>, String> kitchenDishExtrasProvider =
    FutureProvider.family<Map<String, DishExtras>, String>((ref, String kitchenId) async {
  try {
    return await ref.watch(kitchenRepositoryProvider).dishExtras(kitchenId);
  } catch (_) {
    // A failed read is a menu with no sizes and no extras: the dish still sells
    // at its own price, which is what a customer saw before this existed.
    return const <String, DishExtras>{};
  }
});

/// The admin's category list, read once for the dish form and the customer's
/// chips. A failed read is an empty list: the row's own foreign key still
/// refuses a category that is not in the list, which is the rule that matters.
final FutureProvider<List<String>> dishSectionsProvider = FutureProvider<List<String>>(
  (ref) async {
    try {
      return await ref.watch(kitchenRepositoryProvider).dishSections();
    } catch (_) {
      return const <String>[];
    }
  },
);

/// What the customer narrowed the browse to. Screen state, not server state: the
/// filter is applied to the dishes already fetched, so a chip press is instant
/// and costs no request.
final StateProvider<KitchenBrowseFilter> kitchenBrowseFilterProvider =
    StateProvider<KitchenBrowseFilter>((ref) => const KitchenBrowseFilter());

final FutureProviderFamily<List<KitchenDish>, String> kitchenDishesProvider =
    FutureProvider.family<List<KitchenDish>, String>(
  (ref, String kitchenId) => boundedRead(
    ref.watch(kitchenRepositoryProvider).dishes(kitchenId),
    operation: 'kitchen_menu',
  ),
);

/// One live order: the realtime stream when `realtime_enabled` is on, the
/// 3-second poll otherwise — the same shape as the grocery and ride screens.
/// `autoDispose` because the poll is a `Timer.periodic`.
final AutoDisposeStreamProviderFamily<KitchenOrder?, String>
    kitchenOrderProvider =
    StreamProvider.autoDispose.family<KitchenOrder?, String>((ref, String id) {
  final KitchenRepository repository = ref.watch(kitchenRepositoryProvider);
  if (!FeatureFlags.realtimeEnabled) return _pollKitchenOrder(repository, id);
  return withPollFallback<KitchenOrder?>(
    repository.watchOrder(id),
    () => _pollKitchenOrder(repository, id),
  );
});

/// A 3-second snapshot poll that really stops when its listener goes away: an
/// `async*` generator cannot be cancelled while suspended on an `await`, so the
/// timer is cancelled in `onCancel` instead.
Stream<KitchenOrder?> _pollKitchenOrder(
    KitchenRepository repository, String id) {
  final StreamController<KitchenOrder?> controller =
      StreamController<KitchenOrder?>();
  Timer? timer;
  bool cancelled = false;

  Future<void> emit() async {
    try {
      final KitchenOrder? order = await repository.orderById(id);
      if (!cancelled) controller.add(order);
    } catch (error, stack) {
      if (!cancelled) controller.addError(error, stack);
    }
  }

  controller.onListen = () {
    unawaited(emit());
    timer = Timer.periodic(
        const Duration(seconds: 3), (Timer _) => unawaited(emit()));
  };
  controller.onCancel = () {
    cancelled = true;
    timer?.cancel();
    timer = null;
  };
  return controller.stream;
}

/// The customer's kitchen orders, newest first.
final FutureProvider<List<KitchenOrder>> kitchenOrdersProvider =
    FutureProvider<List<KitchenOrder>>(
        (ref) => ref.watch(kitchenRepositoryProvider).orders());

/// Where the signed-in user stands with her own kitchen. The storefront's entry
/// point reads this and nothing else; it is deliberately not cached across
/// sessions, so a kitchen approved five minutes ago is a kitchen.
/// The geocoder the apply form asks for an address. Its own provider so a test
/// can answer without a device: the form's job is to show what it is told, and
/// that is what the test checks.
final Provider<LocationService> kitchenLocationServiceProvider =
    Provider<LocationService>((ref) => const LocationService());

/// What the route guard knows about her kitchen, in three states and not two.
///
/// `unknown` is not `notOwner`. A read that has not happened, or that failed
/// because the network was down, is a question the guard could not answer, and
/// answering it "no" locks a real owner out of her own panel. That is exactly
/// what happened to the owner today while the API hostname was not resolving.
/// Only a known `notOwner` is refused.
enum KitchenOwnerAnswer { unknown, owner, notOwner }

/// The last answer `my_kitchen_status()` gave, where the route guard can read it
/// synchronously: the guard cannot await an RPC.
final StateProvider<KitchenOwnerAnswer> kitchenOwnerSnapshotProvider =
    StateProvider<KitchenOwnerAnswer>((ref) => KitchenOwnerAnswer.unknown);

final FutureProvider<KitchenOwnerStatus> kitchenOwnerStatusProvider =
    FutureProvider<KitchenOwnerStatus>((ref) async {
  try {
    final KitchenOwnerStatus status =
        await ref.watch(kitchenRepositoryProvider).myKitchenStatus();
    // One read, two readers: the entry draws it, and the guard learns whether
    // the answer was "she has a kitchen" or "she does not".
    ref.read(kitchenOwnerSnapshotProvider.notifier).state = status.hasKitchen
        ? KitchenOwnerAnswer.owner
        : KitchenOwnerAnswer.notOwner;
    return status;
  } catch (_) {
    // A read that failed answers nothing. Leaving the guard on `unknown` lets
    // her through to her own panel, which has its own error and is behind RLS.
    rethrow;
  }
});

/// Her store edits: what is waiting for the operator and what came back.
///
/// The settings screen draws four states from this — editable, waiting,
/// rejected with a note, approved — so it is read once and refreshed after a
/// submit or a withdraw, never derived from what the form last sent.
final FutureProvider<List<KitchenChangeRequest>>
    myKitchenChangeRequestsProvider =
    FutureProvider<List<KitchenChangeRequest>>(
  (ref) => ref.watch(kitchenRepositoryProvider).myKitchenChangeRequests(),
);

/// The kitchens the signed-in cook belongs to — her activation gate reads this.
/// Empty is a real answer: the operator has not linked her yet.
final FutureProvider<List<CookKitchen>> myKitchensProvider =
    FutureProvider<List<CookKitchen>>(
        (ref) => ref.watch(kitchenRepositoryProvider).myKitchens());

/// Her menu, including dishes customers cannot see yet.
final FutureProviderFamily<List<KitchenDish>, String> cookMenuProvider =
    FutureProvider.family<List<KitchenDish>, String>(
  (ref, String kitchenId) =>
      ref.watch(kitchenRepositoryProvider).cookMenu(kitchenId),
);

/// One kitchen's orders, for her screen. Invalidated after every action, so the
/// list on screen is what the database answered, not what the button hoped.
final FutureProviderFamily<List<KitchenOrder>, String> cookOrdersProvider =
    FutureProvider.family<List<KitchenOrder>, String>(
  (ref, String kitchenId) =>
      ref.watch(kitchenRepositoryProvider).kitchenOrdersFor(kitchenId),
);

/// The kitchen cart lives under its own preferences key: a grocery basket and a
/// home-cooked dinner are two different orders and must never merge.
class KitchenCartStorage implements CartStorage {
  static const String key = 'kitchen_cart_v1';

  @override
  Future<String?> read() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      return prefs.getString(key);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(String raw) async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, raw);
    } catch (_) {
      // Best effort: losing persistence is better than failing the add.
    }
  }

  @override
  Future<void> clear() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.remove(key);
    } catch (_) {
      // See write().
    }
  }
}

final Provider<CartStorage> kitchenCartStorageProvider = Provider<CartStorage>(
  (ref) => KitchenCartStorage(),
);

final NotifierProvider<KitchenCartController, KitchenCart> kitchenCartProvider =
    NotifierProvider<KitchenCartController, KitchenCart>(
        KitchenCartController.new);

class KitchenCartController extends Notifier<KitchenCart> {
  @override
  KitchenCart build() {
    final CartStorage storage = ref.watch(kitchenCartStorageProvider);
    unawaited(_restore(storage));
    return const KitchenCart();
  }

  Future<void> _restore(CartStorage storage) async {
    final String? raw = await storage.read();
    if (raw == null || raw.isEmpty) return;
    final KitchenCart? restored = KitchenCart.decode(raw);
    if (restored != null && restored.isNotEmpty && state.isEmpty) {
      state = restored;
    }
  }

  /// Adds a dish, naming the kitchen on the first line. A dish from another
  /// kitchen is refused here; the screen asks first and calls [startOver].
  void add(
    KitchenDish dish, {
    String kitchenName = '',
    int qty = 1,
    DishSize? size,
    List<DishAddon> addons = const <DishAddon>[],
  }) {
    if (!state.accepts(dish)) return;
    state = state.add(dish, qty: qty, size: size, addons: addons).named(kitchenName);
    _persist();
  }

  void startOver(KitchenDish dish, {String kitchenName = ''}) {
    state = const KitchenCart().add(dish).named(kitchenName);
    _persist();
  }

  /// Steps one line, named by its [KitchenCartLine.signature]: with sizes in the
  /// cart, a dish id no longer names a line.
  void increment(String signature) {
    final KitchenCartLine? line = state.lines[signature];
    if (line == null) return;
    state = state.setQty(signature, line.qty + 1);
    _persist();
  }

  void decrement(String signature) {
    final KitchenCartLine? line = state.lines[signature];
    if (line == null) return;
    state = state.setQty(signature, line.qty - 1);
    _persist();
  }

  void remove(String signature) {
    state = state.remove(signature);
    _persist();
  }

  /// The dish tile's + and −: they act on the plain line (no size, no extras),
  /// which is the only line a tile can mean. A dish with sizes is chosen on its
  /// page instead, where the size can be picked.
  void incrementDish(String dishId) => increment(KitchenCartLine.keyOf(dishId, null, const <DishAddon>[]));

  void decrementDish(String dishId) => decrement(KitchenCartLine.keyOf(dishId, null, const <DishAddon>[]));

  void clear() {
    state = state.clear();
    unawaited(ref.read(kitchenCartStorageProvider).clear());
  }

  void _persist() =>
      unawaited(ref.read(kitchenCartStorageProvider).write(state.encode()));
}

/// The saved addresses offered at kitchen checkout. It reads the app's one
/// address source — the rider's address book, through `groceryAddressesProvider`
/// — and adapts it, so a rider who saves a new address finds it in both
/// checkouts, and the invented demo rows never appear in either.
final Provider<List<KitchenAddress>> kitchenAddressesProvider =
    Provider<List<KitchenAddress>>((ref) {
  final List<GroceryAddress> source = ref.watch(groceryAddressesProvider);
  return <KitchenAddress>[
    for (final GroceryAddress address in source)
      KitchenAddress(
        id: address.id,
        label: address.label,
        details: address.details,
        isDefault: address.isDefault,
        phone: address.phone,
        lat: address.lat,
        lng: address.lng,
      ),
  ];
});

/// The promo code applied at the kitchen checkout. Validated by the same
/// `validate_promo` function the grocery cart uses.
final NotifierProvider<KitchenCouponController, String?> kitchenCouponProvider =
    NotifierProvider<KitchenCouponController, String?>(
        KitchenCouponController.new);

/// The validated coupon itself, so the cart can show the amount it took off
/// without asking the backend a second time.
final StateProvider<Coupon?> kitchenCouponDiscountProvider =
    StateProvider<Coupon?>((ref) => null);

class KitchenCouponController extends Notifier<String?> {
  @override
  String? build() => null;

  void apply(String code) => state = code.trim().toUpperCase();

  void clear() {
    state = null;
    ref.read(kitchenCouponDiscountProvider.notifier).state = null;
  }
}

/// Checkout draft: everything the kitchen checkout collects before `placeOrder`.
class KitchenCheckoutState {
  const KitchenCheckoutState({
    this.address,
    this.contactPhone = '',
    this.notes = '',
    // Wallet, because it is the only payment the product takes: the customer
    // pays food, service fee and delivery in the app before the order exists.
    this.paymentMethod = 'wallet',
    this.submitting = false,
    this.error,
    this.lastOrderId,
    this.paidPercent = 100,
  });

  final KitchenAddress? address;

  /// The number the driver calls for this order, chosen from the account's
  /// numbers. Written onto the order's address, not onto the account.
  final String contactPhone;
  final String notes;
  final String paymentMethod;
  final bool submitting;

  /// An error code the screen turns into a sentence.
  final String? error;
  final String? lastOrderId;

  /// What he chose to pay now, of the order value (20270204): 50, 75 or 100.
  ///
  /// Held here rather than in the screen so the receipt and the RPC read the
  /// same choice, and so a rebuild cannot silently reset it to 100.
  final int paidPercent;

  bool get ready => address != null;

  KitchenCheckoutState copyWith({
    KitchenAddress? address,
    String? contactPhone,
    String? notes,
    String? paymentMethod,
    bool? submitting,
    String? error,
    String? lastOrderId,
    int? paidPercent,
    bool clearError = false,
  }) =>
      KitchenCheckoutState(
        address: address ?? this.address,
        contactPhone: contactPhone ?? this.contactPhone,
        notes: notes ?? this.notes,
        paymentMethod: paymentMethod ?? this.paymentMethod,
        submitting: submitting ?? this.submitting,
        error: clearError ? null : (error ?? this.error),
        lastOrderId: lastOrderId ?? this.lastOrderId,
        paidPercent: paidPercent ?? this.paidPercent,
      );
}

final NotifierProvider<KitchenCheckoutController, KitchenCheckoutState>
    kitchenCheckoutProvider =
    NotifierProvider<KitchenCheckoutController, KitchenCheckoutState>(
  KitchenCheckoutController.new,
);

class KitchenCheckoutController extends Notifier<KitchenCheckoutState> {
  /// One key per submit attempt, reused if the customer retries after a failure
  /// so the server returns the same order instead of creating a second one.
  String? _submitKey;

  @override
  KitchenCheckoutState build() {
    final List<KitchenAddress> addresses = ref.watch(kitchenAddressesProvider);
    final KitchenAddress? preferred = addresses.isEmpty
        ? null
        : addresses.firstWhere((KitchenAddress a) => a.isDefault,
            orElse: () => addresses.first);
    // The number on the address wins; without one the account's own number is
    // the default, exactly as the grocery checkout does it.
    ref.watch(contactPhonesProvider);
    final String phone = preferred != null && preferred.phone.isNotEmpty
        ? preferred.phone
        : (ref.read(contactPhonesProvider.notifier).preferred?.number ?? '');
    return KitchenCheckoutState(address: preferred, contactPhone: phone);
  }

  void selectAddress(KitchenAddress address) => state = state.copyWith(
        address: address,
        contactPhone:
            address.phone.isEmpty ? state.contactPhone : address.phone,
        clearError: true,
      );

  /// Picks which of the account's numbers the driver calls for this order.
  void selectContactPhone(String number) =>
      state = state.copyWith(contactPhone: number, clearError: true);

  void setNotes(String value) => state = state.copyWith(notes: value);

  void selectPayment(String code) =>
      state = state.copyWith(paymentMethod: code, clearError: true);

  /// «تدفع كام دلوقتي؟» — 50, 75 or 100 of the order value (20270204).
  void selectPaidPercent(int percent) =>
      state = state.copyWith(paidPercent: percent, clearError: true);

  /// Returns the created order, or `null` when validation or creation failed
  /// (the code is in [KitchenCheckoutState.error] for the screen to show).
  Future<KitchenOrder?> placeOrder() async {
    if (state.submitting) return null;
    final KitchenCart cart = ref.read(kitchenCartProvider);
    final String? kitchenId = cart.kitchenId;
    if (cart.isEmpty || kitchenId == null) {
      state = state.copyWith(error: 'empty_cart');
      return null;
    }
    if (state.address == null) {
      state = state.copyWith(error: 'missing_address');
      return null;
    }
    if (state.contactPhone.isEmpty) {
      state = state.copyWith(error: 'missing_phone');
      return null;
    }

    state = state.copyWith(submitting: true, clearError: true);
    final KitchenOrderDraft draft = KitchenOrderDraft(
      kitchenId: kitchenId,
      items: <KitchenOrderItem>[
        for (final KitchenCartLine line in cart.items)
          KitchenOrderItem(
            dishId: line.dish.id,
            name: line.dish.name,
            qty: line.qty,
            // The size's price and unit when she chose a size; the server prices
            // it again from the dish's own rows either way (20270215).
            unitPrice: line.unitPrice,
            unit: line.unit,
            sizeId: line.size?.id,
            sizeName: line.size?.name,
            addons: <KitchenOrderAddon>[
              for (final DishAddon a in line.addons)
                KitchenOrderAddon(id: a.id, name: a.name, price: a.price),
            ],
          ),
      ],
      address: state.address!.copyWith(phone: state.contactPhone),
      paymentMethod: state.paymentMethod,
      paidPercent: state.paidPercent,
      couponCode: ref.read(kitchenCouponProvider),
      idempotencyKey: _submitKey ??= const Uuid().v4(),
      slotLabel: null,
      notes: state.notes.trim().isEmpty ? null : state.notes.trim(),
    );

    try {
      final KitchenOrder order =
          await ref.read(kitchenRepositoryProvider).placeOrder(draft);
      _submitKey = null;
      ref.read(kitchenCartProvider.notifier).clear();
      ref.read(kitchenCouponProvider.notifier).clear();
      state = state.copyWith(
          submitting: false, lastOrderId: order.id, clearError: true);
      return order;
    } on KitchenException catch (error) {
      state = state.copyWith(submitting: false, error: error.code);
      return null;
    } catch (_) {
      state = state.copyWith(submitting: false, error: 'generic');
      return null;
    }
  }
}

/// What her kitchen has earned and what is still on its way.
///
/// `my_kitchen_figures` (migration 20270168) answers it in her terms: orders she
/// cooked this month, orders whose money has not reached her yet, and what those
/// are worth. Read through the server because a cook can read `kitchen_orders`
/// only for her own kitchens and the arithmetic belongs in one place.
///
/// Null means "no answer": demo mode, no session, or a database that has not had
/// the migration applied yet. Every screen that shows these figures must treat
/// null as "say nothing", never as zero — a cook reading «0 طلب» on a night she
/// cooked twelve would believe it.
class KitchenFigures {
  const KitchenFigures({
    required this.monthOrders,
    required this.pendingOrders,
    required this.pendingAmount,
  });

  final int monthOrders;
  final int pendingOrders;
  final double pendingAmount;

  factory KitchenFigures.fromMap(Map<String, dynamic> map) => KitchenFigures(
        monthOrders: Json.integer(map['month_orders']),
        pendingOrders: Json.integer(map['pending_orders']),
        pendingAmount: Json.dbl(map['pending_amount']),
      );
}

final FutureProvider<KitchenFigures?> kitchenFiguresProvider =
    FutureProvider<KitchenFigures?>((ref) async {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  if (client == null) return null;
  try {
    final dynamic result = await client.rpc('my_kitchen_figures');
    if (result is Map) {
      return KitchenFigures.fromMap(Map<String, dynamic>.from(result));
    }
    return null;
  } catch (_) {
    // No session, or the function is not applied yet. Both are "say nothing".
    return null;
  }
});

/// Her week as stored. Empty means she has not set one, and then the open switch
/// alone decides — the same rule `kitchen_open_now` follows in the database.
final FutureProviderFamily<List<KitchenHoursDay>, String> kitchenHoursProvider =
    FutureProvider.family<List<KitchenHoursDay>, String>((ref, String kitchenId) {
  return ref.watch(kitchenRepositoryProvider).kitchenHours(kitchenId);
});
