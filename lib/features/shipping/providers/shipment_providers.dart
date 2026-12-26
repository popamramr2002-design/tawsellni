import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/app_config.dart';
import '../../../core/config/environment.dart';
import '../../../core/config/feature_flags.dart';
import '../../../core/logic/tier_detector.dart';
import '../../../core/network/supabase_providers.dart';
import '../../../core/realtime/poll_fallback.dart';
import '../../../core/services/payment_preference.dart';
import '../../auth/presentation/providers/auth_controller.dart';
import '../../captain/presentation/providers/captain_providers.dart';
import '../../vehicles/domain/entities/vehicle_type.dart';
import '../../vehicles/presentation/providers/vehicle_type_providers.dart';
import '../../../core/settings/service_fees.dart';
import '../../rider_orders/data/service_fares.dart';
import '../../rides/domain/entities/ride_models.dart';
import '../data/demo_shipment_repository.dart';
import '../data/shipment_repository.dart';
import '../data/supabase_shipment_repository.dart';
import '../domain/entities/shipment_models.dart';
import '../domain/ship_pricing.dart';
import '../domain/ship_vehicle_fit.dart';

/// Demo mode (or a signed-out session) keeps the in-memory repository; with
/// credentials the rider-scoped Supabase one is used.
final Provider<ShipmentRepository> shipmentRepositoryProvider =
    Provider<ShipmentRepository>((ref) {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  final String? userId = ref.watch(currentUserProvider)?.id;
  if (!EnvironmentConfig.useBackend ||
      AppConfig.demoMode ||
      client == null ||
      userId == null) {
    final DemoShipmentRepository demo = DemoShipmentRepository();
    ref.onDispose(demo.dispose);
    return demo;
  }
  return SupabaseShipmentRepository(client: client, userId: userId);
});

/// The captain's auction feed: `pending` parcels with no carrier (0054).
///
/// Realtime when `realtime_enabled` is on, the 3-second poll otherwise, so a
/// parcel another captain just accepted disappears from this list.
///
/// A parcel names the vehicle class it needs (`shipments.vehicle_type`), so the
/// board keeps only the classes the vehicle he works with can carry — the same
/// rule the rides feed applies to its own requests. Watching the active vehicle
/// is what re-runs the feed when he switches it: the stream alone wakes only on
/// a change to `shipments`, so a courier who moved from a motorcycle to a car
/// would keep the motorcycle's parcels until some unrelated parcel moved.
final StreamProvider<List<Shipment>> availableShipmentsProvider =
    StreamProvider<List<Shipment>>((ref) {
  final String? activeVehicleType = ref.watch(activeVehicleTypeProvider).valueOrNull;
  // Fills `VehicleTypeCache` before the cards are built: a parcel still holding
  // a legacy key is read as the surviving one, and its label comes from the row.
  ref.watch(vehicleTypeCatalogueProvider);
  final ShipmentRepository repository = ref.watch(shipmentRepositoryProvider);

  Stream<List<Shipment>> forThisVehicle(Stream<List<Shipment>> source) => source.map(
        (List<Shipment> rows) => rows
            .where((Shipment shipment) => shipmentFitsVehicle(
                  shipmentVehicleKey: shipment.vehicleKey,
                  activeVehicleType: activeVehicleType,
                ))
            .toList(growable: false),
      );

  if (!FeatureFlags.realtimeEnabled) return forThisVehicle(_pollAvailable(repository));
  return forThisVehicle(_liveWithSafetyPoll(repository));
});

/// Realtime for the fast path, plus a slow re-query behind it.
///
/// Realtime applies RLS: the moment a parcel is assigned to another courier it
/// leaves *this* courier's readable rows, so the UPDATE that took it is never
/// delivered to him and his board would keep showing a job somebody else already
/// has until he reopened the screen. A short re-query is what makes it vanish
/// while he is looking at it, which is his rule («عند قبول المندوب لطلب يجب عدم
/// عرض الطلب على المناديب فى الشاشة»).
Stream<List<Shipment>> _liveWithSafetyPoll(ShipmentRepository repository) {
  late StreamController<List<Shipment>> controller;
  StreamSubscription<List<Shipment>>? live;
  Timer? poll;

  Future<void> requery() async {
    try {
      final List<Shipment> rows = await repository.watchAvailableShipments().first;
      if (!controller.isClosed) controller.add(rows);
    } catch (error, stack) {
      if (!controller.isClosed) controller.addError(error, stack);
    }
  }

  controller = StreamController<List<Shipment>>(
    onListen: () {
      live = repository
          .watchAvailableShipments()
          .listen(controller.add, onError: controller.addError);
      poll = Timer.periodic(const Duration(seconds: 8), (_) => requery());
    },
    onCancel: () async {
      poll?.cancel();
      await live?.cancel();
    },
  );
  return controller.stream;
}

Stream<List<Shipment>> _pollAvailable(ShipmentRepository repository) async* {
  yield await repository.watchAvailableShipments().first;
  await for (final void _ in Stream<void>.periodic(const Duration(seconds: 3))) {
    yield await repository.watchAvailableShipments().first;
  }
}

/// The parcels this courier is carrying right now, newest assignment first.
///
/// The board's second half. An accepted parcel leaves the auction list and
/// appears here with its next action, and it stays here until it is delivered —
/// without this the board would take a parcel away the moment he accepted it and
/// leave him no way back to it.
///
/// No vehicle filter on purpose: a parcel already in his hands must not vanish
/// because he switched the vehicle he is driving.
final StreamProvider<List<Shipment>> myShipmentsProvider =
    StreamProvider<List<Shipment>>((ref) {
  final ShipmentRepository repository = ref.watch(shipmentRepositoryProvider);
  if (!FeatureFlags.realtimeEnabled) return _pollMine(repository);
  return withPollFallback<List<Shipment>>(
    repository.watchMyShipments(),
    () => _pollMine(repository),
  );
});

/// The parcels this account *sent*, every status, newest first.
///
/// «طلباتي» needs the sender's book: `myShipmentsProvider` above is the
/// courier's (`carrier_id = me`), and a customer who books a parcel is the
/// sender, so it answered nothing and his shipment vanished from the only
/// screen that lists his orders.
final StreamProvider<List<Shipment>> mySentShipmentsProvider =
    StreamProvider<List<Shipment>>((ref) {
  final ShipmentRepository repository = ref.watch(shipmentRepositoryProvider);
  if (!FeatureFlags.realtimeEnabled) return _pollSent(repository);
  return withPollFallback<List<Shipment>>(
    repository.watchSentShipments(),
    () => _pollSent(repository),
  );
});

Stream<List<Shipment>> _pollSent(ShipmentRepository repository) async* {
  yield await repository.watchSentShipments().first;
  await for (final void _ in Stream<void>.periodic(const Duration(seconds: 3))) {
    yield await repository.watchSentShipments().first;
  }
}

Stream<List<Shipment>> _pollMine(ShipmentRepository repository) async* {
  yield await repository.watchMyShipments().first;
  await for (final void _ in Stream<void>.periodic(const Duration(seconds: 3))) {
    yield await repository.watchMyShipments().first;
  }
}

/// Jobs this courier swiped away, by shipment id.
///
/// His rule (24 Dec): rejecting is personal. It hides the card for him alone,
/// writes nothing, leaves the parcel available to every other courier, and comes
/// back on the next list refresh — where he can accept it after all. So this is
/// a local set the board clears when it refreshes, never a server write.
class RejectedShipments extends Notifier<Set<String>> {
  @override
  Set<String> build() => const <String>{};

  void reject(String shipmentId) => state = <String>{...state, shipmentId};

  void restore(String shipmentId) => state = <String>{...state}..remove(shipmentId);

  void clear() => state = const <String>{};
}

final NotifierProvider<RejectedShipments, Set<String>> rejectedShipmentsProvider =
    NotifierProvider<RejectedShipments, Set<String>>(RejectedShipments.new);

/// One shipment, straight from the repository stream. Kept for callers that want
/// the subscription itself; the tracking screen reads [shipmentLiveProvider].
final StreamProviderFamily<Shipment?, String> shipmentByIdProvider =
    StreamProvider.family<Shipment?, String>(
  (ref, String shipmentId) =>
      ref.watch(shipmentRepositoryProvider).watchShipment(shipmentId),
);

/// What `ShipTrackingScreen` actually reads (DEBT-013): the realtime stream when
/// `realtime_enabled` is on, the 3-second poll otherwise — and the poll again if
/// the channel errors (not in the publication, RLS, dropped socket).
final StreamProviderFamily<Shipment?, String> shipmentLiveProvider =
    StreamProvider.family<Shipment?, String>((ref, String shipmentId) {
  final ShipmentRepository repository = ref.watch(shipmentRepositoryProvider);
  if (!FeatureFlags.realtimeEnabled) {
    return _pollShipment(repository, shipmentId);
  }
  return withPollFallback<Shipment?>(
    repository.watchShipment(shipmentId),
    () => _pollShipment(repository, shipmentId),
  );
});

Stream<Shipment?> _pollShipment(
    ShipmentRepository repository, String shipmentId) async* {
  yield await repository.watchShipment(shipmentId).first;
  await for (final void _ in Stream<void>.periodic(const Duration(seconds: 3))) {
    yield await repository.watchShipment(shipmentId).first;
  }
}

/// The rider's newest live shipment (home shortcut and tests).
final StreamProvider<Shipment?> currentShipmentProvider =
    StreamProvider<Shipment?>((ref) {
  final ShipmentRepository repository = ref.watch(shipmentRepositoryProvider);
  if (!FeatureFlags.realtimeEnabled) return _pollCurrentShipment(repository);
  return withPollFallback<Shipment?>(
    repository.watchCurrentShipment(),
    () => _pollCurrentShipment(repository),
  );
});

Stream<Shipment?> _pollCurrentShipment(ShipmentRepository repository) async* {
  yield await repository.watchCurrentShipment().first;
  await for (final void _ in Stream<void>.periodic(const Duration(seconds: 3))) {
    yield await repository.watchCurrentShipment().first;
  }
}

/// The freight fare calculator; a test override changes every price on screen.
/// The service fee is the «شحن وطرود» entry of the admin's `service_fees` row.
final Provider<ShipPricingCalculator> shipPricingProvider =
    Provider<ShipPricingCalculator>(
  (ref) => ShipPricingCalculator(serviceFee: ServiceFees.forService('ship')),
);

/// «الآن» أو «مجدول» on the booking form.
enum ShipScheduleMode { now, scheduled }

/// What the shipping form has collected so far.
class ShipmentBookingState {
  const ShipmentBookingState({
    this.from = RidePlace.none,
    this.to = RidePlace.none,
    this.stops = const <RidePlace>[],
    this.size = ShipmentSize.medium,
    this.vehicleKey = '',
    this.addOnKeys = const <String>{},
    this.scheduleMode = ShipScheduleMode.now,
    this.scheduledAt,
    this.paymentMethod,
    this.senderName = '',
    this.senderPhone = '',
    this.recipientName = '',
    this.recipientPhone = '',
    this.building = '',
    this.apartment = '',
    this.floor = '',
    this.deliveryNotes = '',
    this.packageDescription = '',
    this.paymentChannel = ShipmentPaymentChannel.wallet,
    this.declaredValue = 0,
  });

  final RidePlace from;
  final RidePlace to;
  final List<RidePlace> stops;
  final ShipmentSize size;
  final String vehicleKey;

  /// Keys whose checkbox is ticked, including add-ons the current tier does not
  /// offer (they are ignored by the quote, so switching tier back restores them).
  final Set<String> addOnKeys;
  final ShipScheduleMode scheduleMode;
  final DateTime? scheduledAt;
  final String? paymentMethod;
  final String senderName;
  final String senderPhone;
  final String recipientName;
  final String recipientPhone;
  final String building;
  final String apartment;
  final String floor;
  final String deliveryNotes;

  /// What the parcel is, in the sender's own words. The captain decides
  /// whether to take a parcel partly on this, so it is asked for rather
  /// than left to the size label.
  final String packageDescription;

  /// Who pays for the freight (0054): the captain's wallet or the recipient.
  final ShipmentPaymentChannel paymentChannel;

  /// Declared value of the goods (for insurance), separate from the delivery fee.
  final double declaredValue;

  bool get hasRoute => !from.isEmpty && !to.isEmpty;

  bool get hasSchedule =>
      scheduleMode == ShipScheduleMode.now || scheduledAt != null;

  ShipmentBookingState copyWith({
    RidePlace? from,
    RidePlace? to,
    List<RidePlace>? stops,
    ShipmentSize? size,
    String? vehicleKey,
    Set<String>? addOnKeys,
    ShipScheduleMode? scheduleMode,
    Object? scheduledAt = _sentinel,
    Object? paymentMethod = _sentinel,
    String? senderName,
    String? senderPhone,
    String? recipientName,
    String? recipientPhone,
    String? building,
    String? apartment,
    String? floor,
    String? deliveryNotes,
    String? packageDescription,
    ShipmentPaymentChannel? paymentChannel,
    double? declaredValue,
  }) =>
      ShipmentBookingState(
        from: from ?? this.from,
        to: to ?? this.to,
        stops: stops ?? this.stops,
        size: size ?? this.size,
        vehicleKey: vehicleKey ?? this.vehicleKey,
        addOnKeys: addOnKeys ?? this.addOnKeys,
        scheduleMode: scheduleMode ?? this.scheduleMode,
        scheduledAt: identical(scheduledAt, _sentinel)
            ? this.scheduledAt
            : scheduledAt as DateTime?,
        paymentMethod: identical(paymentMethod, _sentinel)
            ? this.paymentMethod
            : paymentMethod as String?,
        senderName: senderName ?? this.senderName,
        senderPhone: senderPhone ?? this.senderPhone,
        recipientName: recipientName ?? this.recipientName,
        recipientPhone: recipientPhone ?? this.recipientPhone,
        building: building ?? this.building,
        apartment: apartment ?? this.apartment,
        floor: floor ?? this.floor,
        deliveryNotes: deliveryNotes ?? this.deliveryNotes,
        packageDescription: packageDescription ?? this.packageDescription,
        paymentChannel: paymentChannel ?? this.paymentChannel,
        declaredValue: declaredValue ?? this.declaredValue,
      );

  static const Object _sentinel = Object();
}

class ShipmentBookingController extends Notifier<ShipmentBookingState> {
  /// Cash is preselected (or the rider's remembered method), so a parcel that
  /// was never touched still books instead of failing on a missing choice.
  @override
  ShipmentBookingState build() => ShipmentBookingState(
        addOnKeys: ShipmentAddOnCatalog.defaultsFor(RideTier.intra),
        paymentMethod: PaymentPreference.cached,
      );

  void setFrom(RidePlace place) => state = state.copyWith(from: place);

  void setTo(RidePlace place) => state = state.copyWith(to: place);

  void addStop(RidePlace place) =>
      state = state.copyWith(stops: <RidePlace>[...state.stops, place]);

  void setStop(int index, RidePlace place) {
    if (index < 0 || index >= state.stops.length) return;
    final List<RidePlace> next = List<RidePlace>.from(state.stops);
    next[index] = place;
    state = state.copyWith(stops: next);
  }

  void removeStop(int index) {
    if (index < 0 || index >= state.stops.length) return;
    final List<RidePlace> next = List<RidePlace>.from(state.stops)..removeAt(index);
    state = state.copyWith(stops: next);
  }

  void setSize(ShipmentSize size) => state = state.copyWith(size: size);

  void selectVehicle(String key) => state = state.copyWith(vehicleKey: key);

  void toggleAddOn(String key) {
    final Set<String> next = Set<String>.from(state.addOnKeys);
    if (!next.remove(key)) next.add(key);
    state = state.copyWith(addOnKeys: next);
  }

  void setAddOns(Set<String> keys) =>
      state = state.copyWith(addOnKeys: Set<String>.from(keys));

  void useNow() => state = state.copyWith(
        scheduleMode: ShipScheduleMode.now,
        scheduledAt: null,
      );

  /// Switches to «مجدول» before a date has been picked; the CTA stays disabled
  /// until [useSchedule] is called with a real slot.
  void useScheduledMode() =>
      state = state.copyWith(scheduleMode: ShipScheduleMode.scheduled);

  void useSchedule(DateTime at) => state = state.copyWith(
        scheduleMode: ShipScheduleMode.scheduled,
        scheduledAt: at,
      );

  void setPaymentMethod(String? code) {
    final String resolved = PaymentPreference.resolve(code);
    state = state.copyWith(paymentMethod: resolved);
    unawaited(PaymentPreference.save(resolved));
  }

  void setSenderName(String v) => state = state.copyWith(senderName: v);
  void setSenderPhone(String v) => state = state.copyWith(senderPhone: v);
  void setRecipientName(String v) => state = state.copyWith(recipientName: v);
  void setRecipientPhone(String v) =>
      state = state.copyWith(recipientPhone: v);
  void setBuilding(String v) => state = state.copyWith(building: v);
  void setApartment(String v) => state = state.copyWith(apartment: v);
  void setFloor(String v) => state = state.copyWith(floor: v);
  void setDeliveryNotes(String v) => state = state.copyWith(deliveryNotes: v);

  void setPackageDescription(String v) =>
      state = state.copyWith(packageDescription: v);

  void setPaymentChannel(ShipmentPaymentChannel channel) =>
      state = state.copyWith(paymentChannel: channel);

  void setDeclaredValue(double value) =>
      state = state.copyWith(declaredValue: value < 0 ? 0 : value);

  void reset() => state = ShipmentBookingState(
        addOnKeys: ShipmentAddOnCatalog.defaultsFor(RideTier.intra),
        paymentMethod: PaymentPreference.cached,
      );
}

final NotifierProvider<ShipmentBookingController, ShipmentBookingState>
    shipBookingProvider = NotifierProvider<ShipmentBookingController,
        ShipmentBookingState>(ShipmentBookingController.new);

/// The tier of the route being planned, or `null` until both ends are picked.
final Provider<RideTier?> shipTierProvider = Provider<RideTier?>((ref) {
  final ShipmentBookingState draft = ref.watch(shipBookingProvider);
  if (!draft.hasRoute) return null;
  return detectTier(draft.from.asLocation, draft.to.asLocation);
});

/// Straight-line distance of the route being planned, in kilometres.
final Provider<double> shipDistanceProvider = Provider<double>((ref) {
  final ShipmentBookingState draft = ref.watch(shipBookingProvider);
  if (!draft.hasRoute) return 0;
  final List<RidePlace> points = <RidePlace>[draft.from, ...draft.stops, draft.to];
  double total = 0;
  for (int i = 0; i + 1 < points.length; i++) {
    total += distanceKm(points[i].asLocation, points[i + 1].asLocation);
  }
  return total;
});

/// Which vehicle tab the booking form is on: «مندوب توصيل» or «شحن وطرود».
final StateProvider<String> shipServiceModeProvider =
    StateProvider<String>((ref) => 'shipping');

/// The vehicles the current tab offers, from `service_vehicle_types`.
///
/// «مندوب توصيل» is the `inside_city` service, «شحن وطرود» the `freight` one.
/// The admin owns both lists and the fare on each row, so a vehicle added there
/// appears here without a deploy. A card whose row carries no fare is carried
/// as unpriced and the form says «السعر غير متاح» rather than quoting a zero.
final Provider<List<ShipVehicle>> shipVehiclesProvider =
    Provider<List<ShipVehicle>>((ref) {
  final String mode = ref.watch(shipServiceModeProvider);
  final String serviceCode = mode == 'delivery' ? 'inside_city' : 'freight';
  final List<ServiceVehicleType> offers =
      ref.watch(serviceVehicleTypesProvider(serviceCode)).valueOrNull ??
          const <ServiceVehicleType>[];
  // The service's own fare row, used only where a class row is empty. Without
  // it a service whose class rows were never priced cannot be booked at all,
  // even when the admin did set the service price.
  final ServiceFare? scopeFare = ServiceFares.forCode(serviceCode);
  return List<ShipVehicle>.unmodifiable(<ShipVehicle>[
    for (final ServiceVehicleType offer in offers)
      ShipVehicle.fromServiceVehicle(offer, scopeFare: scopeFare),
  ]);
});

/// The vehicle the customer picked, or null until he picks one.
///
/// There is no default. A parcel is booked for a named vehicle and each card
/// shows that vehicle's own price, so the choice has to be his: a preselected
/// first card is a choice the app made for him, and a parcel that exists for a
/// vehicle nobody chose is what left legacy rows with no vehicle at all.
final Provider<ShipVehicle?> shipVehicleProvider = Provider<ShipVehicle?>((ref) {
  final List<ShipVehicle> vehicles = ref.watch(shipVehiclesProvider);
  final String selected = ref.watch(shipBookingProvider).vehicleKey;
  for (final ShipVehicle vehicle in vehicles) {
    if (vehicle.key == selected) return vehicle;
  }
  return null;
});

/// Add-ons offered for the current tier.
final Provider<List<ShipmentAddOn>> shipAddOnsProvider =
    Provider<List<ShipmentAddOn>>((ref) {
  final RideTier? tier = ref.watch(shipTierProvider);
  if (tier == null) return const <ShipmentAddOn>[];
  return ShipmentAddOnCatalog.forTier(tier);
});

/// The fare card of the current selection, or `null` before a route exists.
final Provider<ShipQuote?> shipQuoteProvider = Provider<ShipQuote?>((ref) {
  final RideTier? tier = ref.watch(shipTierProvider);
  final ShipVehicle? vehicle = ref.watch(shipVehicleProvider);
  // No fare on the row means no price to show: the card says «السعر غير متاح»
  // and the form cannot quote a number the admin never set.
  if (tier == null || vehicle == null || !vehicle.priced) return null;
  return ref.watch(shipPricingProvider).quote(
        vehicle: vehicle,
        size: ref.watch(shipBookingProvider).size,
        distanceKm: ref.watch(shipDistanceProvider),
        tier: tier,
        addOnKeys: ref.watch(shipBookingProvider).addOnKeys,
      );
});

/// The return-reason list, from the table the admin owns.
final FutureProvider<List<ShipmentReturnReason>> returnReasonsProvider =
    FutureProvider<List<ShipmentReturnReason>>((Ref ref) {
  return ref.watch(shipmentRepositoryProvider).returnReasons();
});
