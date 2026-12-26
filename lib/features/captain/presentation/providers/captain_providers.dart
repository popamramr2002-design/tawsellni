import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/config/feature_flags.dart';
import '../../../../core/realtime/poll_fallback.dart';

import '../../../../core/di/app_providers.dart';
import '../../data/captain_repository.dart';
import '../../../../core/config/environment.dart';
import '../../../../core/services/location_service.dart';
import '../../../../core/services/request_alert.dart';
import '../../../../core/settings/app_settings.dart';
import '../../../rides/providers/ride_providers.dart';
import '../../../docs/domain/entities/captain_document.dart';
import '../../../vehicles/presentation/providers/vehicle_type_providers.dart';
import '../../../rider_orders/domain/entities/offer_and_trip.dart';
import '../../../rider_orders/domain/entities/ride_request.dart';
import '../../domain/commission.dart';
import '../../domain/entities/captain_models.dart';
import '../../domain/entities/captain_stats.dart';
import '../../domain/trip_ledger.dart';

/// Fallback cadence for the captain feed when realtime is off or the channel
/// fails (DEBT-013/022). Screens read it so the copy and the timer cannot drift.
const Duration captainFeedPollInterval = Duration(seconds: 15);

final FutureProvider<CaptainProfile> captainProfileProvider = FutureProvider<CaptainProfile>(
  (ref) => ref.watch(captainRepositoryProvider).profile(),
);

final FutureProvider<List<CaptainLevel>> captainLevelsProvider =
    FutureProvider<List<CaptainLevel>>((ref) => ref.watch(captainRepositoryProvider).levels());

/// Live feed (DEBT-022): a realtime subscription when `realtime_enabled` is on,
/// otherwise the same 15-second polling the dashboard used to own. Screens call
/// `invalidate`/`.future` on it exactly as before.
final StreamProvider<List<RideRequest>> nearbyRequestsProvider =
    StreamProvider<List<RideRequest>>((ref) {
  // Which requests belong on this board is decided by the vehicle the captain
  // works with (see `_matchesVehicle`). Watching it here is what makes a
  // vehicle switch re-run the query: without it the stream keeps the list it
  // fetched under the old vehicle until some unrelated request happens to
  // change, and a captain who moved from motorcycle to car keeps staring at
  // motorcycle work.
  ref.watch(activeVehicleTypeProvider);
  // Warms `VehicleTypeCache`, so a vehicle key is resolved before a card is
  // built, and carries the service-to-vehicles map the filter reads.
  ref.watch(vehicleTypeCatalogueProvider);
  final Map<String, Set<String>>? serviceVehicles =
      ref.watch(serviceVehicleMapProvider).valueOrNull;
  final CaptainRepository repository = ref.watch(captainRepositoryProvider);
  Stream<List<RideRequest>> poll() async* {
    while (true) {
      yield await repository.nearbyRequests(serviceVehicles: serviceVehicles);
      await Future<void>.delayed(captainFeedPollInterval);
    }
  }

  if (!FeatureFlags.realtimeEnabled) return poll();
  return withPollFallback<List<RideRequest>>(
    repository.watchNearbyRequests(serviceVehicles: serviceVehicles),
    poll,
  );
});

/// The same vehicle switch has to reach the scheduled list, which is filtered
/// the same way and is a plain future that would otherwise never be rebuilt.
final FutureProvider<List<RideRequest>> scheduledRequestsProvider =
    FutureProvider<List<RideRequest>>((ref) {
  ref.watch(activeVehicleTypeProvider);
  ref.watch(vehicleTypeCatalogueProvider);
  return ref.watch(captainRepositoryProvider).scheduledRequests(
        serviceVehicles: ref.watch(serviceVehicleMapProvider).valueOrNull,
      );
});

final FutureProvider<Trip?> activeTripProvider =
    FutureProvider<Trip?>((ref) => ref.watch(captainRepositoryProvider).activeTrip());

/// «رحلاتي» — the finished trips behind the captain drawer row.
final FutureProvider<List<Trip>> completedTripsProvider =
    FutureProvider<List<Trip>>((ref) => ref.watch(captainRepositoryProvider).completedTrips());

/// One finished trip, read in full for its details screen. Keyed by trip id so
/// the route can be opened directly and a pull-to-refresh re-reads the record.
final FutureProviderFamily<Trip?, String> captainTripProvider =
    FutureProvider.family<Trip?, String>(
  (ref, String tripId) => ref.watch(captainRepositoryProvider).tripById(tripId),
);

/// The ledger of one trip: what the commission was and what the earning was.
///
/// Separate from [captainTripProvider] because it is a second read of a
/// different table: a trip record that loads while the ledger is still in
/// flight shows its route and money, and only the earning line waits.
final FutureProviderFamily<TripLedger, String> tripLedgerProvider =
    FutureProvider.family<TripLedger, String>(
  (ref, String tripId) => ref.watch(captainRepositoryProvider).tripLedger(tripId),
);

/// Approved ratings about this captain, anonymous: stars, words, approval
/// date. No author, no trip.
final FutureProvider<List<RatingEntry>> ratingsArchiveProvider =
    FutureProvider<List<RatingEntry>>(
  (ref) => ref.watch(captainRepositoryProvider).ratings(),
);

/// The archive's one number — the same figure the profile shows.
final FutureProvider<RatingSummary> ratingSummaryProvider =
    FutureProvider<RatingSummary>(
  (ref) => ref.watch(captainRepositoryProvider).ratingSummary(),
);

final FutureProvider<List<Violation>> violationsProvider =
    FutureProvider<List<Violation>>((ref) => ref.watch(captainRepositoryProvider).violations());

final FutureProvider<DocumentSummary> documentsSummaryProvider =
    FutureProvider<DocumentSummary>((ref) => ref.watch(documentsRepositoryProvider).summary());

final FutureProvider<VehicleInfo?> vehicleProvider =
    FutureProvider<VehicleInfo?>((ref) => ref.watch(documentsRepositoryProvider).vehicle());

/// Every registered vehicle, the active one first.
final FutureProvider<List<VehicleInfo>> captainVehiclesProvider =
    FutureProvider<List<VehicleInfo>>(
  (ref) => ref.watch(documentsRepositoryProvider).vehicles(),
);

/// The type of the vehicle the captain has activated for work, or null when he
/// has none active — the one value the request filters are built from.
///
/// It is derived from [captainVehiclesProvider] instead of querying the table a
/// second time, so every activation path follows: the vehicle screen and the
/// gate before going online both invalidate that list, and both request
/// providers watch this one. One answer, whichever button flipped it.
final FutureProvider<String?> activeVehicleTypeProvider = FutureProvider<String?>(
  (ref) async {
    final List<VehicleInfo> vehicles = await ref.watch(captainVehiclesProvider.future);
    for (final VehicleInfo vehicle in vehicles) {
      if (vehicle.isActive && vehicle.verified) return vehicle.type;
    }
    return null;
  },
);

/// Step 10: one aggregate per window, computed in the repository.
final FutureProviderFamily<CaptainStats, CaptainPeriod> captainStatsProvider =
    FutureProvider.family<CaptainStats, CaptainPeriod>(
  (ref, CaptainPeriod period) => ref.watch(captainRepositoryProvider).stats(period),
);

/// Commission base rate from `app_settings.pricing_rules` when the row exists
/// (DEBT-028), otherwise the shipped 10%. The level discount still comes from
/// the captain's level, exactly like `commission_rate_for()` in SQL.
/// The loud alert that a request landed. On web it is the browser's own
/// notification plus a beep; off web the OS banner is FCM's and this is silent.
final Provider<RequestAlert> requestAlertProvider =
    Provider<RequestAlert>((ref) => createRequestAlert());

/// Whether this device can hand the app a position right now: the permission is
/// granted and a fix comes back. Distribution only reaches a captain whose
/// location is fresh, so the switch refuses without one instead of taking him
/// online invisible. True when there is no backend to distribute from (demo).
final FutureProvider<bool> captainLocationReadyProvider = FutureProvider<bool>((ref) async {
  if (!EnvironmentConfig.useBackend) return true;
  const LocationService location = LocationService();
  if (!await location.hasPermission()) return false;
  await location.currentPosition();
  return true;
});

/// The rate the money actually charges this captain, from
/// `my_commission_rate()`: an admin override for a window, else the company
/// rate, minus his level discount. Null while it loads, in demo mode, or when
/// the server cannot answer; [commissionCalculatorProvider] then falls back to
/// the settings row minus the level.
final FutureProvider<double?> myCommissionRateProvider =
    FutureProvider<double?>((ref) => ref.watch(captainRepositoryProvider).myCommissionRate());

final Provider<CommissionCalculator> commissionCalculatorProvider =
    Provider<CommissionCalculator>((ref) {
  final AppSettings settings =
      ref.watch(appSettingsProvider).valueOrNull ?? AppSettings.defaults;
  return CommissionCalculator(
    baseRate: settings.commissionRides,
    exactRate: ref.watch(myCommissionRateProvider).valueOrNull,
  );
});

/// Body of the "go online" switch: enforces document approval before offers can flow.
class CaptainAvailability extends StateNotifier<AsyncValue<bool>> {
  CaptainAvailability(this._ref) : super(const AsyncValue<bool>.data(false)) {
    _sync();
  }

  final Ref _ref;

  Future<void> _sync() async {
    try {
      final CaptainProfile profile = await _ref.read(captainProfileProvider.future);
      if (mounted) state = AsyncValue<bool>.data(profile.active);
    } catch (error, stack) {
      if (mounted) state = AsyncValue<bool>.error(error, stack);
    }
  }

  Future<void> toggle(bool value) async {
    final AsyncValue<bool> previous = state;
    state = AsyncValue<bool>.data(value);
    try {
      await _ref.read(captainRepositoryProvider).setActive(value);
      _ref.invalidate(captainProfileProvider);
      // The heartbeat follows the switch: on starts sending positions, off stops.
      // Rebuilding the live provider re-reads the server's verdict and reschedules.
      _ref.invalidate(captainLiveAvailabilityProvider);
    } catch (error) {
      state = previous;
      rethrow;
    }
  }
}

final StateNotifierProvider<CaptainAvailability, AsyncValue<bool>> captainAvailabilityProvider =
    StateNotifierProvider<CaptainAvailability, AsyncValue<bool>>(CaptainAvailability.new);

/// The server's answer to "am I available right now", and the heartbeat that
/// keeps it true.
///
/// His rule (24 Dec): «طول ما الموقع مش مفعل للمستخدم يعتبر غير متاح.» Availability
/// is a position arriving now, so while the switch is on the app sends one every
/// half window — two beats inside one window, so a single lost beat does not
/// expire him — and re-reads the server's verdict after each one. Nothing here
/// invents a window: the interval comes from the answer, which carries the
/// panel's number.
class CaptainLiveAvailability extends StateNotifier<AsyncValue<CaptainAvailabilityState>> {
  CaptainLiveAvailability(this._ref)
      : super(const AsyncValue<CaptainAvailabilityState>.loading()) {
    unawaited(refresh());
  }

  final Ref _ref;
  Timer? _beat;

  @override
  void dispose() {
    _beat?.cancel();
    _beat = null;
    super.dispose();
  }

  Future<void> refresh() async {
    try {
      final CaptainAvailabilityState answer =
          await _ref.read(captainRepositoryProvider).availability();
      if (!mounted) return;
      state = AsyncValue<CaptainAvailabilityState>.data(answer);
      _schedule(answer);
    } catch (error, stack) {
      _beat?.cancel();
      _beat = null;
      if (mounted) state = AsyncValue<CaptainAvailabilityState>.error(error, stack);
    }
  }

  void _schedule(CaptainAvailabilityState answer) {
    _beat?.cancel();
    _beat = null;
    // Off means nothing to keep alive. On means one beat every half window.
    // A window of zero means the server did not give one (demo, or an answer
    // that did not arrive), and the app never beats against a window it was not
    // given.
    if (!answer.isOnline || answer.validitySeconds <= 0) return;
    _beat = Timer.periodic(
      Duration(seconds: answer.heartbeatSeconds),
      (Timer timer) => unawaited(_beatOnce()),
    );
  }

  Future<void> _beatOnce() async {
    try {
      final GeoPoint point = await const LocationService().currentPosition();
      await _ref.read(captainRepositoryProvider).setCaptainLocation(point.lat, point.lng, true);
      await refresh();
    } catch (_) {
      // A position that cannot be read is not a position: the beat stops, the
      // server's own window expires him, and the screen says why. Nothing is
      // invented here.
      _beat?.cancel();
      _beat = null;
      await refresh();
    }
  }
}

final StateNotifierProvider<CaptainLiveAvailability, AsyncValue<CaptainAvailabilityState>>
    captainLiveAvailabilityProvider =
    StateNotifierProvider<CaptainLiveAvailability, AsyncValue<CaptainAvailabilityState>>(
        CaptainLiveAvailability.new);

/// The captain's service switches, from the panel's list. Invalidated after a
/// toggle so the row shows what the server stored rather than what was tapped.
final FutureProvider<List<CaptainServiceToggle>> captainServiceTogglesProvider =
    FutureProvider<List<CaptainServiceToggle>>((ref) async {
  return ref.watch(captainRepositoryProvider).myServiceToggles();
});
