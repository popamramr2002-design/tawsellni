import 'dart:async';
import '../../vehicles/presentation/providers/vehicle_type_providers.dart';
import '../../vehicles/domain/entities/vehicle_type.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/app_config.dart';
import '../../../core/config/environment.dart';
import '../../../core/config/feature_flags.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/logic/tier_detector.dart';
import '../../../core/network/supabase_providers.dart';
import '../../../core/observability/app_logger.dart';
import '../../../core/di/app_providers.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json_utils.dart';
import '../../../core/realtime/location_broadcast.dart';
import '../../../core/realtime/poll_fallback.dart';
import '../../../core/services/location_service.dart';
import '../../../core/settings/app_settings.dart';
import '../../../core/settings/service_fees.dart';
import '../../../core/settings/app_settings_repository.dart';
import '../../../core/services/payment_preference.dart';
import '../../../core/services/saved_places_service.dart';
import '../../auth/presentation/providers/auth_controller.dart';
import '../../rider_orders/data/service_fares.dart';
import '../../rider_orders/data/vehicle_options.dart';
import '../../rider_orders/domain/entities/service_type.dart';
import '../../rider_orders/presentation/providers/order_providers.dart'
    show catalogRefreshTickProvider, serviceTypesProvider;
import '../../rider_orders/data/orders_repository.dart' show OrdersRepository;
import '../data/demo_ride_repository.dart';
import '../data/pricing_repository.dart';
import '../data/ride_repository.dart';
import '../data/supabase_ride_repository.dart';
import '../domain/entities/ride_models.dart';
import '../domain/pricing_rules.dart';
import '../domain/ride_pricing.dart';
import '../domain/ride_vehicles.dart';

/// Demo mode (or a signed-out session) keeps the in-memory repository; with
/// credentials the rider-scoped Supabase one is the only source.
final Provider<RideRepository> rideRepositoryProvider =
    Provider<RideRepository>((ref) {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  final String? userId = ref.watch(currentUserProvider)?.id;
  final bool guestMode = ref.watch(guestModeProvider);
  if (!EnvironmentConfig.useBackend ||
      AppConfig.demoMode ||
      client == null ||
      (userId == null && !guestMode)) {
    final DemoRideRepository demo = DemoRideRepository();
    ref.onDispose(demo.dispose);
    return demo;
  }
  return SupabaseRideRepository(client: client, userId: userId);
});

/// Geolocation used by «استخدام موقعي الحالي»; overridden in tests so no
/// platform channel is reached.
final Provider<LocationService> locationServiceProvider =
    Provider<LocationService>((ref) => const LocationService());

/// Saved places («المنزل»، «العمل»…) for the booking screen shortcuts. Uses
/// `public.saved_places` for a signed-in rider and the device cache otherwise.
final Provider<SavedPlacesService> savedPlacesServiceProvider =
    Provider<SavedPlacesService>((ref) {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  final String? userId = ref.watch(currentUserProvider)?.id;
  if (!EnvironmentConfig.useBackend ||
      AppConfig.demoMode ||
      client == null ||
      userId == null) {
    return const SavedPlacesService();
  }
  return SavedPlacesService(client: client, userId: userId);
});

final FutureProvider<List<SavedPlace>> savedPlacesProvider =
    FutureProvider<List<SavedPlace>>(
        (ref) => ref.watch(savedPlacesServiceProvider).load());

/// Whether the maps draw real OpenStreetMap tiles. Tests (and a device with no
/// network budget) switch it off and get the schematic fallback instead.
final Provider<bool> mapTilesEnabledProvider = Provider<bool>((ref) => true);

/// Governates of `public.governorates` for the location picker.
final FutureProvider<List<Governorate>> governoratesProvider =
    FutureProvider<List<Governorate>>(
        (ref) => ref.watch(rideRepositoryProvider).governorates());

/// Neighborhoods of one governorate.
final FutureProviderFamily<List<Neighborhood>, String> neighborhoodsProvider =
    FutureProvider.family<List<Neighborhood>, String>(
  (ref, String governorateId) =>
      ref.watch(rideRepositoryProvider).neighborhoods(governorateId),
);

/// One ride, live. Realtime (Supabase stream) when `realtime_enabled` is on,
/// otherwise a 3-second poll — the fallback the spec asks for.
final StreamProviderFamily<Ride?, String> rideByIdProvider =
    StreamProvider.family<Ride?, String>(
  (ref, String rideId) => ref.watch(rideRepositoryProvider).watchRide(rideId),
);

/// The provider the tracking screen actually reads: the realtime stream when
/// `realtime_enabled` is on, the 3-second poll otherwise — and the poll again
/// if the channel errors out ([withPollFallback]).
final StreamProviderFamily<Ride?, String> rideLiveProvider =
    StreamProvider.family<Ride?, String>((ref, String rideId) {
  final RideRepository repository = ref.watch(rideRepositoryProvider);
  if (!FeatureFlags.realtimeEnabled) return _pollRide(repository, rideId);
  return withPollFallback<Ride?>(
    repository.watchRide(rideId),
    () => _pollRide(repository, rideId),
  );
});

Stream<Ride?> _pollRide(RideRepository repository, String rideId) async* {
  yield await repository.watchRide(rideId).first;
  await for (final void _ in Stream<void>.periodic(const Duration(seconds: 3))) {
    yield await repository.watchRide(rideId).first;
  }
}

/// The rider's newest live ride (used by the home screen shortcut and tests).
final StreamProvider<Ride?> currentRideProvider = StreamProvider<Ride?>(
    (ref) => ref.watch(rideRepositoryProvider).watchCurrentRide());

/// The chat thread: realtime subscription when the flag is on, 3-second poll
/// otherwise (and on a channel error) — the same two paths as the ride itself.
final StreamProviderFamily<List<RideMessage>, String> rideMessagesProvider =
    StreamProvider.family<List<RideMessage>, String>((ref, String rideId) {
  final RideRepository repository = ref.watch(rideRepositoryProvider);
  if (!FeatureFlags.realtimeEnabled) return _pollMessages(repository, rideId);
  return withPollFallback<List<RideMessage>>(
    repository.watchMessages(rideId),
    () => _pollMessages(repository, rideId),
  );
});

Stream<List<RideMessage>> _pollMessages(
    RideRepository repository, String rideId) async* {
  yield await repository.watchMessages(rideId).first;
  await for (final void _ in Stream<void>.periodic(const Duration(seconds: 3))) {
    yield await repository.watchMessages(rideId).first;
  }
}

/// Repository that loads the public `app_settings` rows once and caches them.
final Provider<AppSettingsRepository> appSettingsRepositoryProvider =
    Provider<AppSettingsRepository>((ref) {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  if (client == null || !EnvironmentConfig.useBackend) {
    return AppSettingsRepository();
  }
  return AppSettingsRepository(client: client);
});

/// Public settings, always resolving to [AppSettings.defaults] on failure.
final FutureProvider<AppSettings> appSettingsProvider =
    FutureProvider<AppSettings>((ref) async {
  try {
    return await ref.watch(appSettingsRepositoryProvider).load();
  } catch (error, stack) {
    // These are the panel's public settings, commissions and cancellation
    // numbers among them, and they still fall back to the shipped defaults so no
    // screen loses its layout. That is the same substitution this change removed
    // from the fare, and it is not fixed here: the three readers
    // (`captain_providers`, `route_preview_screen`, `captain_school_screen`) ask
    // for `.valueOrNull ?? AppSettings.defaults` themselves, so they have to
    // change together. What this line does is stop the failure being invisible.
    AppLogger.instance.error('app_settings_fallback', error: error, stack: stack);
    return AppSettings.defaults;
  }
});

/// The admin's `app_settings.pricing_rules` row. `null` without a project (the
/// `/connect` screen or a demo build), which keeps every fare on the built-in
/// [PricingRules.defaults] — the numbers Steps 5–6 shipped.
final Provider<PricingRepository?> pricingRepositoryProvider =
    Provider<PricingRepository?>((ref) {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  if (client == null || !EnvironmentConfig.useBackend) return null;
  return PricingRepository(client: client);
});

/// The panel's rules, a failure, or the shipped defaults when there is no panel.
///
/// A missing row and demo mode keep [PricingRules.defaults]: that is a
/// configuration state, not a failure. A failed read throws instead. A fare is a
/// number about money, and a built-in number standing in for the panel's rules
/// is a promise the app cannot keep, because the server charges from the real
/// rules. The booking screen says the price could not be loaded and offers a
/// retry; booking waits.
final FutureProvider<PricingRules> pricingRulesProvider =
    FutureProvider<PricingRules>((ref) async {
  final PricingRepository? repository = ref.watch(pricingRepositoryProvider);
  if (repository == null) return PricingRules.defaults;
  try {
    return await repository.loadRules() ?? PricingRules.defaults;
  } catch (error, stack) {
    throw AppException.from(error, stack: stack, operation: 'pricing_rules_read');
  }
});

/// The calculator reads the stored rules as soon as they arrive; until then (and
/// on any failure) it uses the defaults, which reproduce the shipped fares.
final Provider<RidePricingCalculator> ridePricingCalculatorProvider =
    Provider<RidePricingCalculator>((ref) {
  final PricingRules rules =
      ref.watch(pricingRulesProvider).valueOrNull ?? PricingRules.defaults;
  // The platform fee is the admin's `service_fees` row, the «ركاب» entry.
  return RidePricingCalculator(
    rules: rules,
    serviceFee: ServiceFees.forService('ride'),
  );
});

/// The pricing dependency under the name Step 6 asks for. It is the same
/// stateless calculator the quote providers use, so a test override of either
/// provider changes every fare on the booking screen.
final Provider<RidePricingCalculator> pricingProvider =
    Provider<RidePricingCalculator>(
        (ref) => ref.watch(ridePricingCalculatorProvider));

/// Peak surge that applies right now; tests override it to `0`.
final Provider<double> surgeRateProvider = Provider<double>(
    (ref) => ref.watch(pricingProvider).surgeRateAt(DateTime.now()));

/// What the booking screen has collected so far.
class RideBookingState {
  const RideBookingState({
    this.from = RidePlace.none,
    this.to = RidePlace.none,
    this.stops = const <RidePlace>[],
    this.vehicleKey = '',
    this.paymentMethod = PaymentPreference.cash,
  });

  final RidePlace from;
  final RidePlace to;
  final List<RidePlace> stops;
  final String vehicleKey;
  final String? paymentMethod;

  bool get hasRoute => !from.isEmpty && !to.isEmpty;

  RideBookingState copyWith({
    RidePlace? from,
    RidePlace? to,
    List<RidePlace>? stops,
    String? vehicleKey,
    Object? paymentMethod = _sentinel,
  }) =>
      RideBookingState(
        from: from ?? this.from,
        to: to ?? this.to,
        stops: stops ?? this.stops,
        vehicleKey: vehicleKey ?? this.vehicleKey,
        paymentMethod: identical(paymentMethod, _sentinel)
            ? this.paymentMethod
            : paymentMethod as String?,
      );

  static const Object _sentinel = Object();
}

class RideBookingController extends Notifier<RideBookingState> {
  /// Cash is preselected (or the rider's remembered method), so a draft that
  /// was never touched still books instead of failing on a missing choice.
  @override
  RideBookingState build() =>
      RideBookingState(paymentMethod: PaymentPreference.cached);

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

  void selectVehicle(String key) => state = state.copyWith(vehicleKey: key);

  void setPaymentMethod(String? code) {
    final String resolved = PaymentPreference.resolve(code);
    state = state.copyWith(paymentMethod: resolved);
    unawaited(PaymentPreference.save(resolved));
  }

  void reset() =>
      state = RideBookingState(paymentMethod: PaymentPreference.cached);
}

final NotifierProvider<RideBookingController, RideBookingState>
    rideBookingProvider = NotifierProvider<RideBookingController,
        RideBookingState>(RideBookingController.new);

/// The tier of the route being planned, or `null` until both ends are picked.
final Provider<RideTier?> bookingTierProvider = Provider<RideTier?>((ref) {
  final RideBookingState draft = ref.watch(rideBookingProvider);
  if (!draft.hasRoute) return null;
  return detectTier(draft.from.asLocation, draft.to.asLocation);
});

/// Straight-line distance of the route being planned, in kilometres.
final Provider<double> bookingDistanceProvider = Provider<double>((ref) {
  final RideBookingState draft = ref.watch(rideBookingProvider);
  if (!draft.hasRoute) return 0;
  final List<RidePlace> points = <RidePlace>[draft.from, ...draft.stops, draft.to];
  double total = 0;
  for (int i = 0; i + 1 < points.length; i++) {
    total += distanceKm(points[i].asLocation, points[i + 1].asLocation);
  }
  return total;
});

/// The `service_types` scope a mode is priced from.
String scopeForMode(String mode) => mode == 'inter' ? 'intercity' : 'inside_city';

/// Drops the vehicles the admin switched off and prices the rest.
///
/// The rows ARE the list: a class the admin did not put in this zone is not
/// offered, the name on the card is the name he gave it, the order is his
/// `sort_order`, and the fare is that class's own row. Nothing here enumerates
/// vehicle keys and nothing here carries a price — both come from the panel.
List<RideVehicle> _pricedRideVehicles(
  List<ServiceVehicleType> offers,
  String mode,
) {
  final String scope = scopeForMode(mode);
  final List<RideVehicle> out = <RideVehicle>[];
  for (final ServiceVehicleType offer in offers) {
    // The class's own name decides which option row it reads.
    if (!VehicleOptionsSettings.isRideVehicleVisible(mode, offer.key, label: offer.label)) continue;
    // Priced from the row itself; the bare card carries no fare of its own.
    final RideVehicle bare = RideVehicle.fromOffer(
      offer,
      icon: vehicleIcon(offer.key),
      baseFare: 0,
      perKm: 0,
    );
    final FareLine fare = VehicleFareResolver.forRide(
      bare,
      scopeCode: scope,
      classFare: offer,
    );
    out.add(RideVehicle.fromOffer(
      offer,
      icon: vehicleIcon(offer.key),
      baseFare: fare.baseFare,
      perKm: fare.perKm,
      minFare: fare.minFare,
      // The row is the only thing that can price this class. A row with no
      // fare is a gap the panel has to fill, not a licence to borrow the
      // zone's number.
      fareKnown: offer.baseFare != null ||
          offer.perKm != null ||
          offer.minFare != null,
    ));
  }
  final Map<String, int> order = <String, int>{
    for (final ServiceVehicleType offer in offers) offer.key: offer.sortOrder,
  };
  out.sort((RideVehicle a, RideVehicle b) =>
      (order[a.key] ?? 0).compareTo(order[b.key] ?? 0));
  return List<RideVehicle>.unmodifiable(out);
}

/// The panel's rows for one scope, or an empty list while they are in flight.
List<ServiceVehicleType> _offersFor(Ref ref, String scope) =>
    ref.watch(serviceVehicleTypesProvider(scope)).valueOrNull ??
    const <ServiceVehicleType>[];

/// Vehicle cards allowed for the current tier (empty before the tier exists).
final Provider<List<RideVehicle>> bookingVehiclesProvider =
    Provider<List<RideVehicle>>((ref) {
  ref.watch(catalogRefreshTickProvider);
  final RideTier? tier = ref.watch(bookingTierProvider);
  if (tier == null) return const <RideVehicle>[];
  final String mode = tier == RideTier.intra ? 'intra' : 'inter';
  return _pricedRideVehicles(_offersFor(ref, scopeForMode(mode)), mode);
});

/// The selected vehicle, defaulting to the first card of the tier.
final Provider<RideVehicle?> bookingVehicleProvider =
    Provider<RideVehicle?>((ref) {
  final List<RideVehicle> vehicles = ref.watch(bookingVehiclesProvider);
  if (vehicles.isEmpty) return null;
  final String selected = ref.watch(rideBookingProvider).vehicleKey;
  for (final RideVehicle vehicle in vehicles) {
    if (vehicle.key == selected) return vehicle;
  }
  return vehicles.first;
});

/// ADR-002 — the captain position broadcast (null in demo mode).
final Provider<LocationBroadcast?> locationBroadcastProvider =
    Provider<LocationBroadcast?>((ref) {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  if (client == null) return null;
  return LocationBroadcast(client);
});

/// Live captain positions of one ride. The channel is removed when the screen
/// stops watching (autoDispose → onCancel in LocationBroadcast).
final AutoDisposeStreamProviderFamily<LocationBroadcastPayload, String>
    captainPositionProvider = StreamProvider.autoDispose
        .family<LocationBroadcastPayload, String>((ref, String rideId) {
  final LocationBroadcast? broadcast = ref.watch(locationBroadcastProvider);
  if (broadcast == null) {
    return const Stream<LocationBroadcastPayload>.empty();
  }
  return broadcast.subscribeToLocation(rideId);
});

/// Which ride product the screen is: the plain booking flow (`any`, the
/// pre-Part-I default), inside the city (`intra`) or between cities (`inter`).
///
/// The tier the mode forces. `any` keeps the detector's answer; `intra` fixes
/// Intra; `inter` promotes a same-neighbourhood trip to Inter so the vehicles
/// and the price match the screen the rider chose.
RideTier? tierForMode(RideMode mode, RideTier? detected) {
  if (detected == null) return null;
  return switch (mode) {
    RideMode.any => detected,
    RideMode.intra => RideTier.intra,
    RideMode.inter =>
      detected == RideTier.travel ? RideTier.travel : RideTier.inter,
  };
}


final ProviderFamily<RideTier?, RideMode> bookingModeTierProvider =
    Provider.family<RideTier?, RideMode>(
  (ref, RideMode mode) => tierForMode(mode, ref.watch(bookingTierProvider)),
);

/// Vehicle cards for a mode, from the panel's rows for that zone. Empty until
/// the rows arrive — there is no list in the app to fall back to.
final ProviderFamily<List<RideVehicle>, RideMode> bookingModeVehiclesProvider =
    Provider.family<List<RideVehicle>, RideMode>((ref, RideMode mode) {
  ref.watch(catalogRefreshTickProvider);
  final RideTier? tier = ref.watch(bookingTierProvider);
  if (tier == null) return const <RideVehicle>[];
  return _pricedRideVehicles(
    _offersFor(ref, scopeForMode(mode.name)),
    mode.name,
  );
});

final ProviderFamily<RideVehicle?, RideMode> bookingModeVehicleProvider =
    Provider.family<RideVehicle?, RideMode>((ref, RideMode mode) {
  final List<RideVehicle> vehicles =
      ref.watch(bookingModeVehiclesProvider(mode));
  if (vehicles.isEmpty) return null;
  final String selected = ref.watch(rideBookingProvider).vehicleKey;
  for (final RideVehicle vehicle in vehicles) {
    if (vehicle.key == selected) return vehicle;
  }
  return vehicles.first;
});

/// The fare card of the current selection, or `null` before a route exists.
final Provider<RideQuote?> bookingQuoteProvider = Provider<RideQuote?>((ref) {
  final RideVehicle? vehicle = ref.watch(bookingVehicleProvider);
  final RideTier? tier = ref.watch(bookingTierProvider);
  if (vehicle == null || tier == null) return null;
  return ref.watch(pricingProvider).quote(
        vehicle: vehicle,
        distanceKm: ref.watch(bookingDistanceProvider),
        tier: tier,
        surgeRate: ref.watch(surgeRateProvider),
      );
});

/// [bookingQuoteProvider] priced at the mode's tier.
final ProviderFamily<RideQuote?, RideMode> bookingModeQuoteProvider =
    Provider.family<RideQuote?, RideMode>((ref, RideMode mode) {
  final RideVehicle? vehicle = ref.watch(bookingModeVehicleProvider(mode));
  final RideTier? tier = ref.watch(bookingModeTierProvider(mode));
  if (vehicle == null || tier == null) return null;
  // No quote until the rules are actually in hand. The calculator below can
  // always compute *a* number, and without this line that number is the built-in
  // default: a fare the server will not honour.
  if (!ref.watch(pricingRulesProvider).hasValue) return null;
  return ref.watch(pricingProvider).quote(
        vehicle: vehicle,
        distanceKm: ref.watch(bookingDistanceProvider),
        tier: tier,
        surgeRate: ref.watch(surgeRateProvider),
      );
});

/// The rider's own pickup code, read straight from her request row.
///
/// The tracking stream already carries `ride_pin`, and this is the belt for a
/// row that arrived without it: the rider's card hides itself when the code is
/// empty, and a captain who asks for a code she cannot see turns the start gate
/// into a deadlock. The read is her own row under the existing policy, so a
/// refusal (a ride that is not hers, a signed-out session) is `null` and the
/// card stays hidden rather than showing an error.
final AutoDisposeFutureProviderFamily<String?, String> riderRidePinProvider =
    FutureProvider.autoDispose.family<String?, String>((ref, String rideId) async {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  if (client == null || rideId.isEmpty) return null;
  try {
    final dynamic row = await client
        .from('requests')
        .select('ride_pin')
        .eq('id', rideId)
        .maybeSingle();
    if (row is! Map) return null;
    final String code = '${row['ride_pin'] ?? ''}'.trim();
    return code.isEmpty ? null : code;
  } catch (error, stack) {
    AppLogger.instance.error('rider_ride_pin_failed', error: error, stack: stack);
    return null;
  }
});

/// The fare the server will actually charge, for the vehicle the rider picked.
///
/// The card used to show the device's own arithmetic — `base + per_km × km`,
/// with no per-minute term — while the server charged the class row in full.
/// Two numbers for one ride, and the rider finds out at the end. This asks the
/// same function the insert trigger calls, so the number on the card is the
/// number that is charged.
///
/// `null` while it loads or when the call fails: the card falls back to its own
/// estimate rather than showing nothing, and the booking is still priced by the
/// server at submission.
final FutureProviderFamily<double?, RideMode> serverFareProvider =
    FutureProvider.family<double?, RideMode>((ref, RideMode mode) {
  final RideVehicle? vehicle = ref.watch(bookingModeVehicleProvider(mode));
  if (vehicle == null) return null;
  return ref.watch(serverFaresProvider(mode)).valueOrNull?[vehicle.key];
});

/// The same server fare, for every class the zone offers.
///
/// The card showed the server's number while the chips still showed the
/// device's: a chip read 64 above a total of 73 for one ride, so the rider
/// compared classes on one number and was charged another. Asking once per class
/// is the only way the two can agree, and every number on this step then comes
/// from the function the insert trigger calls.
final FutureProviderFamily<Map<String, double?>, RideMode> serverFaresProvider =
    FutureProvider.family<Map<String, double?>, RideMode>((ref, RideMode mode) async {
  final List<RideVehicle> vehicles = ref.watch(bookingModeVehiclesProvider(mode));
  final double km = ref.watch(bookingDistanceProvider);
  if (vehicles.isEmpty || km <= 0) return const <String, double?>{};
  // Debounce on the route settling. Moving the pin rebuilds this provider, which
  // disposes the previous future: its answer is dropped, not shown, so a fare for
  // a route the rider has already left can never land on the card. Waiting here
  // means one call when the pin stops, not one per adjustment.
  final Future<List<ServiceType>> servicesFuture =
      ref.watch(serviceTypesProvider.future);
  var disposed = false;
  // A cancellable wait, not a bare `Future.delayed`: a widget test that tears
  // the tree down before the debounce elapses leaves a pending timer behind, and
  // Flutter's test binding fails the test for it. Cancelling on dispose means the
  // wait ends with the provider instead of outliving it.
  final Completer<void> settled = Completer<void>();
  final Timer debounce = Timer(const Duration(milliseconds: 700), () {
    if (!settled.isCompleted) settled.complete();
  });
  ref.onDispose(() {
    disposed = true;
    debounce.cancel();
    if (!settled.isCompleted) settled.complete();
  });
  await settled.future;
  // The pin moved while we waited: the route this fare belongs to is gone, so do
  // not even ask. A stale answer is worse than an estimate, because it is
  // confidently wrong instead of roughly right.
  if (disposed) return const <String, double?>{};
  final List<ServiceType> services = await servicesFuture;
  if (disposed) return const <String, double?>{};
  final String code = scopeForMode(mode.name);
  final ServiceType service = services.firstWhere(
    (ServiceType item) => item.code == code,
    orElse: () => ServiceType.fallback.first,
  );
  final OrdersRepository repository = ref.read(ordersRepositoryProvider);
  final double durationMin = GeoMath.estimateMinutes(km);
  Future<double?> priceOf(RideVehicle vehicle) async {
    try {
      return await repository.quoteFare(
        service: service,
        distanceKm: km,
        durationMin: durationMin,
        variant: vehicle.key,
      );
    } catch (error, stack) {
      // One class failing is not the whole row failing: its chip keeps the
      // device estimate while the rest show the server's number.
      AppLogger.instance.error('ride_class_fare_failed', error: error, stack: stack);
      return null;
    }
  }

  final List<double?> fares =
      await Future.wait(<Future<double?>>[for (final RideVehicle v in vehicles) priceOf(v)]);
  if (disposed) return const <String, double?>{};
  return <String, double?>{
    for (int i = 0; i < vehicles.length; i++) vehicles[i].key: fares[i],
  };
});

/// The rider's own delivery code, or `null` when there is nothing to show.
///
/// `rider_delivery_code` (20270161) is `security definer` and answers the
/// request's own rider and nobody else, so every refusal here is `null` rather
/// than an error: the card that reads this hides itself, and a missing code
/// must never make the tracking screen look broken.
final AutoDisposeFutureProviderFamily<String?, String> riderDeliveryCodeProvider =
    FutureProvider.autoDispose.family<String?, String>((ref, String rideId) async {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  if (client == null || rideId.isEmpty) return null;
  try {
    final dynamic answer = await client.rpc(
      'rider_delivery_code',
      params: <String, dynamic>{'p_request_id': rideId},
    );
    final Map<String, dynamic> row = Json.map(answer);
    if (row['ok'] != true) return null;
    final String code = '${row['code'] ?? ''}'.trim();
    return code.isEmpty ? null : code;
  } catch (error, stack) {
    AppLogger.instance.error('rider_delivery_code_failed', error: error, stack: stack);
    return null;
  }
});
