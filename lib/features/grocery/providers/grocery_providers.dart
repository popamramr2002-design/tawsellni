import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../../core/config/environment.dart';
import '../../../core/config/feature_flags.dart';
import '../../../core/network/supabase_providers.dart';
import '../../../core/realtime/poll_fallback.dart';
import '../../../core/settings/service_fees.dart';
import '../../auth/presentation/providers/auth_controller.dart';
import '../../market/data/delivery_quote.dart';
import '../../market/data/market_zones.dart';
import '../../profile/data/address_book_store.dart';
import '../../profile/data/contact_phones_store.dart';
import '../../profile/domain/entities/delivery_address.dart';
import '../../rider_orders/domain/entities/ride_request.dart' show GeoPoint;
import '../../rider_orders/presentation/providers/order_providers.dart';
import '../data/cart_storage.dart';
import '../data/demo_grocery_repository.dart';
import '../data/grocery_repository.dart';
import '../data/supabase_grocery_repository.dart';
import '../domain/entities/cart_model.dart';
import '../domain/entities/coupon_model.dart';
import '../domain/entities/grocery_order_model.dart';
import '../domain/entities/product_model.dart';
import '../../../core/l10n/app_ar_strings.dart';

/// Arabic copy for the address book, read from the generated string map so no
/// new literal enters the i18n baseline.
String _copy(String key) => kArabicStrings[key] ?? key;

/// Demo when there is no project (or `DEMO_MODE`), Supabase otherwise.
final Provider<GroceryRepository> groceryRepositoryProvider =
    Provider<GroceryRepository>((ref) {
  final client = ref.watch(supabaseClientProvider);
  if (!EnvironmentConfig.useBackend ||
      client == null ||
      ref.watch(demoModeProvider)) {
    return DemoGroceryRepository();
  }
  return SupabaseGroceryRepository(
    client: client,
    userId: ref.watch(currentUserProvider)?.id,
  );
});

final FutureProvider<List<GroceryCategory>> groceryCategoriesProvider =
    FutureProvider<List<GroceryCategory>>(
  (ref) => ref.watch(groceryRepositoryProvider).categories(),
);

/// Products of one aisle (`null` = every aisle).
final FutureProviderFamily<List<GroceryProduct>, String?> productsProvider =
    FutureProvider.family<List<GroceryProduct>, String?>(
  (ref, String? categoryId) =>
      ref.watch(groceryRepositoryProvider).products(categoryId: categoryId),
);

/// One live order for `/grocery/order/:id` (DEBT-015): the realtime stream when
/// `realtime_enabled` is on, the 3-second poll otherwise — and the poll again if
/// the channel errors, the same shape as the ride and shipment screens.
///
/// `autoDispose` on purpose: the poll is a `Timer.periodic`, so a kept-alive
/// family entry would keep polling one order every 3 seconds after the screen
/// was popped. With no listener the subscription (and its timer) is cancelled.
final AutoDisposeStreamProviderFamily<GroceryOrder?, String>
    groceryOrderProvider =
    StreamProvider.autoDispose.family<GroceryOrder?, String>((ref, String id) {
  final GroceryRepository repository = ref.watch(groceryRepositoryProvider);
  if (!FeatureFlags.realtimeEnabled) return _pollGroceryOrder(repository, id);
  return withPollFallback<GroceryOrder?>(
    repository.watchOrder(id),
    () => _pollGroceryOrder(repository, id),
  );
});

/// A 3-second snapshot poll that really stops when its listener goes away.
///
/// An `async*` generator cannot be cancelled while it is suspended on an
/// `await`, so its `Timer.periodic` keeps ticking after the screen is popped.
/// The controller below cancels the timer in `onCancel`, which is why
/// [groceryOrderProvider] is `autoDispose`.
Stream<GroceryOrder?> _pollGroceryOrder(
    GroceryRepository repository, String id) {
  final StreamController<GroceryOrder?> controller =
      StreamController<GroceryOrder?>();
  Timer? timer;
  bool cancelled = false;

  Future<void> emit() async {
    try {
      final GroceryOrder? order = await repository.orderById(id);
      if (!cancelled) controller.add(order);
    } catch (error, stack) {
      if (!cancelled) controller.addError(error, stack);
    }
  }

  controller.onListen = () {
    unawaited(emit());
    timer = Timer.periodic(const Duration(seconds: 3), (Timer _) {
      unawaited(emit());
    });
  };
  controller.onCancel = () {
    cancelled = true;
    timer?.cancel();
    timer = null;
  };
  return controller.stream;
}

/// The signed-in user's orders, for the «البقالة» tab of `/deliveries`.
final FutureProvider<List<GroceryOrder>> groceryOrdersProvider =
    FutureProvider<List<GroceryOrder>>(
        (ref) => ref.watch(groceryRepositoryProvider).orders());

final FutureProviderFamily<GroceryProduct?, String> productByIdProvider =
    FutureProvider.family<GroceryProduct?, String>(
  (ref, String id) => ref.watch(groceryRepositoryProvider).productById(id),
);

/// How long `/grocery` waits after the last keystroke before committing the
/// query. The screen owns the timer; this provider only carries the value so
/// tests can set it to `Duration.zero`.
final Provider<Duration> groceryDebounceProvider = Provider<Duration>(
  (ref) => const Duration(milliseconds: 300),
);

/// Search for one query string. Debouncing happens in the screen (`_search`
/// timer), so only the settled query ever reaches the repository.
final productSearchProvider = FutureProvider.autoDispose
    .family<List<GroceryProduct>, String>((ref, String query) async {
  final String needle = query.trim();
  if (needle.isEmpty) return const <GroceryProduct>[];
  return ref.read(groceryRepositoryProvider).search(needle);
});

/// Selected aisle chip; `null` = "الكل".
final StateProvider<String?> selectedGroceryCategoryProvider =
    StateProvider<String?>((ref) => null);

/// Raw text in the search field. The debounce lives in [productSearchProvider].
final StateProvider<String> groceryQueryProvider =
    StateProvider<String>((ref) => '');

final Provider<CartStorage> cartStorageProvider = Provider<CartStorage>(
  (ref) => SharedPrefsCartStorage(),
);

/// The cart, hydrated from [CartStorage] on first read and written back after
/// every mutation.
final NotifierProvider<GroceryCartController, GroceryCart> groceryCartProvider =
    NotifierProvider<GroceryCartController, GroceryCart>(
        GroceryCartController.new);

class GroceryCartController extends Notifier<GroceryCart> {
  @override
  GroceryCart build() {
    final CartStorage storage = ref.watch(cartStorageProvider);
    unawaited(_restore(storage));
    return const GroceryCart();
  }

  Future<void> _restore(CartStorage storage) async {
    final String? raw = await storage.read();
    if (raw == null || raw.isEmpty) return;
    final GroceryCart? restored = GroceryCart.decode(raw);
    // A cart filled while the async read was in flight wins over the snapshot.
    if (restored != null && restored.isNotEmpty && state.isEmpty) {
      state = restored;
    }
  }

  void add(GroceryProduct product, {int qty = 1}) {
    state = state.add(product, qty: qty);
    _persist();
  }

  void increment(String productId) {
    state = state.setQty(productId, state.qtyOf(productId) + 1);
    _persist();
  }

  void decrement(String productId) {
    state = state.setQty(productId, state.qtyOf(productId) - 1);
    _persist();
  }

  void remove(String productId) {
    state = state.remove(productId);
    _persist();
  }

  void clear() {
    state = state.clear();
    unawaited(ref.read(cartStorageProvider).clear());
  }

  void _persist() =>
      unawaited(ref.read(cartStorageProvider).write(state.encode()));
}

/// The promo code currently applied at `/cart`.
final NotifierProvider<AppliedCouponController, Coupon?> appliedCouponProvider =
    NotifierProvider<AppliedCouponController, Coupon?>(
        AppliedCouponController.new);

class AppliedCouponController extends Notifier<Coupon?> {
  @override
  Coupon? build() => null;

  void apply(Coupon coupon) => state = coupon;

  void clear() => state = null;
}

/// Money block for `/cart` and `/checkout`; recomputed whenever the cart or the
/// coupon changes so both screens always show the same numbers.
final Provider<GroceryTotals> cartTotalsProvider =
    Provider<GroceryTotals>((ref) {
  final GroceryCart cart = ref.watch(groceryCartProvider);
  final Coupon? coupon = ref.watch(appliedCouponProvider);
  final double discount = coupon?.discountFor(cart.subtotal) ?? 0;
  // Both fees are the admin panel's: the delivery fee comes from the طازة
  // regions (`app_settings.market_zones`), the service fee from
  // `app_settings.service_fee`. The constants in `cart_model.dart` only apply
  // when neither has been saved, and `place_grocery_order` applies the same
  // rule on the server so the cart and the receipt agree.
  // The fee is the server's answer, never a number computed here: the same
  // `delivery_quote` the receipt comes from. The region's fixed fee is only
  // what is shown while there is no server to ask, and when the call fails the
  // totals say so instead of presenting a guess as the price.
  final AsyncValue<DeliveryQuote?> quoted = ref.watch(deliveryQuoteProvider);
  final MarketZone? zone =
      MarketZones.zoneFor(ref.watch(orderDraftProvider).pickup);
  final double deliveryFee =
      quoted.valueOrNull?.fee ?? zone?.deliveryFee ?? groceryDeliveryFee;
  return GroceryTotals.of(
    cart,
    discount: discount,
    deliveryFee: deliveryFee,
    serviceFee: ServiceFees.forService('grocery'),
    pricingFailed: quoted.hasError,
  );
});

/// What the server says this delivery costs, for the point the order is going
/// to. One source for the fee: the cart renders it and never recomputes it.
///
/// `null` where there is no server (demo, offline); the region's fee is shown
/// then. A failed call surfaces as an error, so the cart can say it could not
/// price instead of quietly charging something else.
final FutureProvider<DeliveryQuote?> deliveryQuoteProvider =
    FutureProvider<DeliveryQuote?>((ref) async {
  final OrderDraft draft = ref.watch(orderDraftProvider);
  final GeoPoint point = draft.dropoff ?? draft.pickup;
  if (!point.isValid) return null;
  return DeliveryQuotes.fetch(point);
});

/// Saved addresses available at checkout, adapted from the rider's address book
/// (`addressBookProvider`). The three invented rows the demo repository shipped
/// are no longer offered: a checkout that offers an address the rider never
/// saved is a checkout that sends an order somewhere he does not live.
final Provider<List<GroceryAddress>> groceryAddressesProvider =
    Provider<List<GroceryAddress>>((ref) {
  final List<DeliveryAddress> book = ref.watch(addressBookProvider);
  return <GroceryAddress>[
    for (final DeliveryAddress address in book) groceryAddressOf(address),
  ];
});

/// One saved address in the shape the grocery order stores.
GroceryAddress groceryAddressOf(DeliveryAddress address) => GroceryAddress(
      id: address.id,
      label: address.label,
      details: address.oneLine,
      isDefault: address.isDefault,
      phone: address.phone,
      lat: address.lat,
      lng: address.lng,
    );

enum GrocerySlotMode { now, scheduled }

extension GrocerySlotModeX on GrocerySlotMode {
  String get label => switch (this) {
        GrocerySlotMode.now => 'الآن (٣٠–٤٥ دقيقة)',
        GrocerySlotMode.scheduled => 'مجدول',
      };
}

/// Checkout draft: everything `/checkout` collects before `placeOrder`.
class CheckoutState {
  const CheckoutState({
    this.address,
    this.contactPhone = '',
    this.slotMode = GrocerySlotMode.now,
    this.scheduledAt,
    this.slotLabel,
    this.notes = '',
    this.paymentMethod = 'cash',
    this.submitting = false,
    this.error,
    this.lastOrderId,
  });

  final GroceryAddress? address;

  /// The number the driver calls for this order, chosen from the account's
  /// numbers. Carried on the order with the address.
  final String contactPhone;
  final GrocerySlotMode slotMode;
  final DateTime? scheduledAt;
  final String? slotLabel;
  final String notes;

  /// Always set: `cash` until the user picks something else, so no screen has
  /// to substitute a default of its own.
  final String paymentMethod;
  final bool submitting;
  final String? error;
  final String? lastOrderId;

  bool get ready =>
      address != null &&
      (slotMode == GrocerySlotMode.now ||
          (scheduledAt != null && slotLabel != null));

  CheckoutState copyWith({
    GroceryAddress? address,
    String? contactPhone,
    GrocerySlotMode? slotMode,
    DateTime? scheduledAt,
    String? slotLabel,
    String? notes,
    String? paymentMethod,
    bool? submitting,
    String? error,
    String? lastOrderId,
    bool clearError = false,
    bool clearSchedule = false,
    bool clearSlotLabel = false,
  }) =>
      CheckoutState(
        address: address ?? this.address,
        contactPhone: contactPhone ?? this.contactPhone,
        slotMode: slotMode ?? this.slotMode,
        scheduledAt: clearSchedule ? null : (scheduledAt ?? this.scheduledAt),
        slotLabel: clearSchedule || clearSlotLabel
            ? null
            : (slotLabel ?? this.slotLabel),
        notes: notes ?? this.notes,
        paymentMethod: paymentMethod ?? this.paymentMethod,
        submitting: submitting ?? this.submitting,
        error: clearError ? null : (error ?? this.error),
        lastOrderId: lastOrderId ?? this.lastOrderId,
      );
}

final NotifierProvider<CheckoutController, CheckoutState> checkoutProvider =
    NotifierProvider<CheckoutController, CheckoutState>(CheckoutController.new);

class CheckoutController extends Notifier<CheckoutState> {
  /// One key per submit attempt, reused if the user retries after a failure so
  /// the server returns the same order instead of creating a second one
  /// (`idempotency_keys`, migration 0045/0050).
  String? _submitKey;

  @override
  CheckoutState build() {
    final List<GroceryAddress> addresses = ref.watch(groceryAddressesProvider);
    final GroceryAddress? preferred = addresses.isEmpty
        ? null
        : addresses.firstWhere((GroceryAddress a) => a.isDefault,
            orElse: () => addresses.first);
    // Watch the list so a number added on another screen reaches the draft.
    ref.watch(contactPhonesProvider);
    final String phone = preferred != null && preferred.phone.isNotEmpty
        ? preferred.phone
        : (ref.read(contactPhonesProvider.notifier).preferred?.number ?? '');
    return CheckoutState(address: preferred, contactPhone: phone);
  }

  /// Picks a saved address. Its own contact number wins; an address saved
  /// without one keeps the number already chosen.
  void selectAddress(GroceryAddress address) {
    state = state.copyWith(
      address: address,
      contactPhone: address.phone.isEmpty ? state.contactPhone : address.phone,
      clearError: true,
    );
  }

  /// Picks which of the account's numbers the driver calls.
  void selectContactPhone(String number) =>
      state = state.copyWith(contactPhone: number, clearError: true);

  void useNow() {
    state = state.copyWith(
        slotMode: GrocerySlotMode.now, clearSchedule: true, clearError: true);
  }

  /// Picks the day only; the time window is a second, explicit choice so the
  /// user can see which windows exist before one is preselected.
  ///
  /// Noon is deliberate: `scheduled_at` is converted to UTC on insert, and a
  /// midnight timestamp would land on the previous day for Egypt (UTC+2).
  void scheduleDate(DateTime date) {
    final DateTime at = DateTime(date.year, date.month, date.day, 12);
    state = state.copyWith(
      slotMode: GrocerySlotMode.scheduled,
      scheduledAt: at,
      clearSlotLabel: true,
      clearError: true,
    );
  }

  /// Picks the time window for the day already chosen in [scheduleDate]; the
  /// date is not passed again, so the screen keeps no second copy of it.
  void selectSlot(String slot) {
    state = state.copyWith(
      slotMode: GrocerySlotMode.scheduled,
      slotLabel: slot,
      clearError: true,
    );
  }

  void setNotes(String value) => state = state.copyWith(notes: value);

  void selectPayment(String code) =>
      state = state.copyWith(paymentMethod: code);

  /// Returns the created order, or `null` when validation/creation failed (the
  /// error is in [CheckoutState.error] for the screen to show).
  Future<GroceryOrder?> placeOrder() async {
    if (state.submitting) return null;
    final GroceryCart cart = ref.read(groceryCartProvider);
    final GroceryTotals totals = ref.read(cartTotalsProvider);
    if (cart.isEmpty) {
      state = state.copyWith(error: 'السلة فارغة، أضف منتجًا أولًا.');
      return null;
    }
    if (ref.read(currentUserProvider) == null) {
      state = state.copyWith(
        error: _copy('checkoutSignInRequired'),
      );
      return null;
    }
    if (state.address == null) {
      state = state.copyWith(
        error: _copy('checkoutAddressRequired'),
      );
      return null;
    }
    if (state.contactPhone.isEmpty) {
      state = state.copyWith(error: _copy('checkoutPhoneRequired'));
      return null;
    }
    if (state.slotMode == GrocerySlotMode.scheduled &&
        (state.scheduledAt == null || state.slotLabel == null)) {
      state = state.copyWith(error: 'اختر موعد التوصيل.');
      return null;
    }

    state = state.copyWith(submitting: true, clearError: true);
    final Coupon? coupon = ref.read(appliedCouponProvider);
    final GroceryOrderDraft draft = GroceryOrderDraft(
      items: <GroceryOrderItem>[
        for (final GroceryCartLine line in cart.items)
          GroceryOrderItem(
            productId: line.product.id,
            name: line.product.name,
            qty: line.qty,
            unitPrice: line.product.price,
          ),
      ],
      subtotal: totals.subtotal,
      deliveryFee: totals.deliveryFee,
      serviceFee: totals.serviceFee,
      discount: totals.discount,
      total: totals.total,
      address: state.address!.copyWith(phone: state.contactPhone),
      paymentMethod: state.paymentMethod,
      couponCode: totals.discount > 0 ? coupon?.code : null,
      idempotencyKey: _submitKey ??= const Uuid().v4(),
      scheduledAt: state.scheduledAt,
      slotLabel: state.slotLabel ?? GrocerySlotMode.now.label,
      notes: state.notes.trim().isEmpty ? null : state.notes.trim(),
    );

    try {
      final GroceryOrder order =
          await ref.read(groceryRepositoryProvider).placeOrder(draft);
      _submitKey = null;
      ref.read(groceryCartProvider.notifier).clear();
      ref.read(appliedCouponProvider.notifier).clear();
      state = state.copyWith(
          submitting: false, lastOrderId: order.id, clearError: true);
      return order;
    } catch (error) {
      final String message = error is GroceryException
          ? error.message
          : 'تعذّر إتمام الطلب. حاول مرة أخرى.';
      state = state.copyWith(submitting: false, error: message);
      return null;
    }
  }
}
