import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/di/app_providers.dart';
import '../../data/booking_rules.dart';
import '../../data/vehicle_options.dart';
import '../../../../core/utils/formatters.dart';
import '../../domain/entities/offer_and_trip.dart';
import '../../domain/entities/ride_request.dart';
import '../../domain/entities/service_type.dart';
import '../../domain/pricing_engine.dart';

final FutureProvider<List<ServiceType>> serviceTypesProvider = FutureProvider<List<ServiceType>>(
  (ref) => ref.watch(ordersRepositoryProvider).serviceTypes(),
);

/// Bumped after the admin rows are re-read on pull-to-refresh, so screens that
/// read the static catalogue classes rebuild with the new show/hide decisions.
final StateProvider<int> catalogRefreshTickProvider = StateProvider<int>((ref) => 0);

final Provider<PricingEngine> pricingEngineProvider = Provider<PricingEngine>((ref) {
  return const PricingEngine();
});

/// In-progress order being composed on the home / create / confirm screens.
class OrderDraft {
  const OrderDraft({
    this.service,
    this.variant,
    this.pickup = const GeoPoint(lat: 30.0444, lng: 31.2357, address: 'وسط البلد، القاهرة'),
    this.dropoff,
    this.stops = const <GeoPoint>[],
    this.mode = TripMode.oneWay,
    this.notes = '',
    this.riderPrice,
    this.scheduledAt,
    this.paymentMethod = 'cash',
  });

  final ServiceType? service;
  final String? variant;
  final GeoPoint pickup;
  final GeoPoint? dropoff;
  final List<GeoPoint> stops;
  final TripMode mode;
  final String notes;
  final double? riderPrice;
  final DateTime? scheduledAt;
  final String paymentMethod;

  bool get isReady => service != null && dropoff != null && dropoff!.isValid;

  /// True when the rider asked for more than one destination. Those trips are
  /// billed by the hour (`hourlyRate`) instead of per kilometre.
  bool get isMultiDestination => mode == TripMode.multiStop || stops.isNotEmpty;

  /// Catalogue key of the selected vehicle (`inside_city:ملاكي`), used for its
  /// admin artwork, visibility and hourly fare.
  String? get vehicleKey {
    final ServiceType? service = this.service;
    if (service == null) return null;
    final String? variant = this.variant;
    return variant == null ? service.code : '${service.code}:$variant';
  }

  /// Freight and parcel orders must say what is being shipped, because that
  /// text is what the captain reads before accepting. «طرود» inside the city
  /// and outside it counts too, so the rule follows the selected vehicle.
  bool get requiresShipmentDetails {
    final ServiceType? service = this.service;
    if (service == null) return false;
    if (service.scope == ServiceScope.freight || service.scope == ServiceScope.parcel) {
      return true;
    }
    return variant == 'طرود' || variant == 'الطرود';
  }

  /// Null when the notes are acceptable for this order, otherwise the Arabic
  /// reason shown under the notes field and before submitting.
  String? get shipmentDetailsError {
    if (!requiresShipmentDetails) return null;
    final int min = BookingRules.shipmentNotesMinChars;
    if (notes.trim().length >= min) return null;
    return 'اكتب تفاصيل الشحنة في التعليقات ($min حرفًا على الأقل) حتى يعرف الكابتن ما ينقل.';
  }

  /// Whether another stop fits within the admin limit.
  bool get canAddStop => stops.length < BookingRules.maxExtraStops;

  /// Admin hourly fare for the selected vehicle, when configured.
  double get hourlyRate {
    final String? key = vehicleKey;
    final double? configured = key == null ? null : VehicleOptionsSettings.hourlyRateFor(key);
    return configured ?? service?.hourlyRate ?? 0;
  }

  double get distanceKm {
    if (dropoff == null) return 0;
    double total = GeoMath.roadKm(pickup.lat, pickup.lng, dropoff!.lat, dropoff!.lng);
    GeoPoint previous = dropoff!;
    for (final GeoPoint stop in stops) {
      total += GeoMath.roadKm(previous.lat, previous.lng, stop.lat, stop.lng);
      previous = stop;
    }
    return double.parse(total.toStringAsFixed(2)); // format-ok: rounds the stored total, the screen prints it through Numbers
  }

  double get durationMin {
    if (distanceKm == 0) return 0;
    return GeoMath.estimateMinutes(mode == TripMode.roundTrip ? distanceKm * 2 : distanceKm);
  }

  FareEstimate? estimateFor(
    ServiceType service, {
    double? distanceKm,
    double? durationMin,
  }) {
    return const PricingEngine().estimate(
      service: service,
      distanceKm: distanceKm ?? this.distanceKm,
      durationMin: durationMin ?? this.durationMin,
      roundTrip: mode == TripMode.roundTrip,
      extraStops: stops.length,
      multiDestination: isMultiDestination,
      hourlyRate: hourlyRate,
    );
  }

  OrderDraft copyWith({
    ServiceType? service,
    String? variant,
    GeoPoint? pickup,
    GeoPoint? dropoff,
    List<GeoPoint>? stops,
    TripMode? mode,
    String? notes,
    double? riderPrice,
    DateTime? scheduledAt,
    bool clearSchedule = false,
    bool clearDropoff = false,
    bool clearVariant = false,
    String? paymentMethod,
  }) =>
      OrderDraft(
        service: service ?? this.service,
        variant: clearVariant ? null : (variant ?? this.variant),
        pickup: pickup ?? this.pickup,
        dropoff: clearDropoff ? null : (dropoff ?? this.dropoff),
        stops: stops ?? this.stops,
        mode: mode ?? this.mode,
        notes: notes ?? this.notes,
        riderPrice: riderPrice ?? this.riderPrice,
        scheduledAt: clearSchedule ? null : (scheduledAt ?? this.scheduledAt),
        paymentMethod: paymentMethod ?? this.paymentMethod,
      );

  Map<String, dynamic> toPersistable() => <String, dynamic>{
        'service_type_id': service?.id,
        'variant': variant,
        'pickup': pickup.toMap(),
        'dropoff': dropoff?.toMap(),
        'stops': stops.map((GeoPoint p) => p.toMap()).toList(),
        'trip_mode': mode.apiValue,
        'notes': notes,
        'rider_price': riderPrice,
        'scheduled_at': scheduledAt?.toIso8601String(),
        'payment_method': paymentMethod,
      };
}

class OrderDraftController extends StateNotifier<OrderDraft> {
  OrderDraftController()
      : super(OrderDraft(paymentMethod: BookingRules.defaultPaymentMethod));

  void selectService(ServiceType service, {String? variant}) {
    // Selecting a base service must drop the previous vehicle variant, otherwise
    // «فان» would stay attached to a service that has no such option.
    _refreshPrice(
      state.copyWith(
        service: service,
        variant: variant,
        clearVariant: variant == null,
        riderPrice: null,
      ),
    );
  }

  void setVariant(String? variant) => _refreshPrice(
        state.copyWith(variant: variant, clearVariant: variant == null),
      );

  void setPickup(GeoPoint point) =>
      _refreshPrice(state.copyWith(pickup: point));

  void clearDropoff() {
    state = state.copyWith(clearDropoff: true, riderPrice: null);
  }

  void setDropoff(GeoPoint point) =>
      _refreshPrice(state.copyWith(dropoff: point));

  void addStop(GeoPoint point) =>
      _refreshPrice(state.copyWith(stops: <GeoPoint>[...state.stops, point]));

  /// Re-picks one existing extra stop without changing the route order.
  void replaceStop(int index, GeoPoint point) {
    if (index < 0 || index >= state.stops.length) return;
    final List<GeoPoint> stops = List<GeoPoint>.of(state.stops);
    stops[index] = point;
    _refreshPrice(state.copyWith(stops: stops));
  }

  void removeStop(int index) {
    if (index < 0 || index >= state.stops.length) return;
    final List<GeoPoint> stops = List<GeoPoint>.of(state.stops)..removeAt(index);
    // Dropping the last stop turns the trip back into a plain one-way route.
    final TripMode mode = stops.isEmpty && state.mode == TripMode.multiStop
        ? TripMode.oneWay
        : state.mode;
    _refreshPrice(state.copyWith(stops: stops, mode: mode));
  }

  /// Applies a new draft and re-estimates the suggested fare when a service is
  /// already selected, so the price always matches the current route.
  void _refreshPrice(OrderDraft next) {
    final ServiceType? service = next.service;
    state = service == null
        ? next
        : next.copyWith(riderPrice: next.estimateFor(service)?.suggested);
  }

  void setMode(TripMode mode) => _refreshPrice(state.copyWith(mode: mode));

  void setNotes(String notes) => state = state.copyWith(notes: notes);

  void setPrice(double price) => state = state.copyWith(riderPrice: price);

  void setSchedule(DateTime? when) =>
      state = when == null ? state.copyWith(clearSchedule: true) : state.copyWith(scheduledAt: when);

  void setPaymentMethod(String method) => state = state.copyWith(paymentMethod: method);

  void reset() => state = OrderDraft(paymentMethod: BookingRules.defaultPaymentMethod);
}

final StateNotifierProvider<OrderDraftController, OrderDraft> orderDraftProvider =
    StateNotifierProvider<OrderDraftController, OrderDraft>((ref) => OrderDraftController());

final FutureProviderFamily<RideRequest?, String> requestByIdProvider =
    FutureProvider.family<RideRequest?, String>((ref, id) {
  return ref.watch(ordersRepositoryProvider).requestById(id);
});

/// The move that ended this order, for the word the customer reads: «مرفوض»
/// when the admin refused it before anybody took it, «ملغي» when he stopped it
/// after it started. Null while it has not been moderated.
final FutureProviderFamily<String?, String> orderModerationOutcomeProvider =
    FutureProvider.family<String?, String>((ref, id) {
  return ref.watch(ordersRepositoryProvider).moderationOutcome(id);
});

final StreamProvider<List<RideRequest>> myRequestsProvider =
    StreamProvider<List<RideRequest>>((ref) {
  return ref.watch(ordersRepositoryProvider).watchMyRequests();
});

final StreamProviderFamily<List<DriverOffer>, String> offersProvider =
    StreamProvider.family<List<DriverOffer>, String>((ref, requestId) {
  return ref.watch(ordersRepositoryProvider).watchOffers(requestId);
});

final StreamProviderFamily<Trip?, String> tripStreamProvider =
    StreamProvider.family<Trip?, String>((ref, tripId) {
  return ref.watch(ordersRepositoryProvider).watchTrip(tripId);
});

final StreamProviderFamily<({double lat, double lng}), String> captainLocationProvider =
    StreamProvider.family<({double lat, double lng}), String>((ref, tripId) {
  return ref.watch(ordersRepositoryProvider).watchCaptainLocation(tripId);
});

final FutureProviderFamily<List<Trip>, bool> myTripsProvider =
    FutureProvider.family<List<Trip>, bool>((ref, finished) {
  return ref.watch(ordersRepositoryProvider).myTrips(finished: finished);
});

final FutureProviderFamily<Trip?, String> tripForRequestProvider =
    FutureProvider.family<Trip?, String>((ref, requestId) {
  return ref.watch(ordersRepositoryProvider).tripForRequest(requestId);
});
