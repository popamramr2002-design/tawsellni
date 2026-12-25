import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/config/feature_flags.dart';
import '../../../../core/realtime/poll_fallback.dart';

import '../../../../core/di/app_providers.dart';
import '../../data/captain_repository.dart';
import '../../../../core/settings/app_settings.dart';
import '../../../rides/providers/ride_providers.dart';
import '../../../docs/domain/entities/captain_document.dart';
import '../../../rider_orders/domain/entities/offer_and_trip.dart';
import '../../../rider_orders/domain/entities/ride_request.dart';
import '../../domain/commission.dart';
import '../../domain/entities/captain_models.dart';
import '../../domain/entities/captain_stats.dart';

/// Fallback cadence for the captain feed when realtime is off or the channel
/// fails (DEBT-013/022). Screens read it so the copy and the timer cannot drift.
const Duration captainFeedPollInterval = Duration(seconds: 15);

final FutureProvider<CaptainProfile> captainProfileProvider = FutureProvider<CaptainProfile>(
  (ref) => ref.watch(captainRepositoryProvider).profile(),
);

/// The cash line on the request screen (20270213). Auto-disposed with the screen
/// and refreshed with the request, because what he is holding changes when he
/// settles.
final AutoDisposeFutureProviderFamily<CaptainCashPreview?, String> captainCashPreviewProvider =
    FutureProvider.autoDispose.family<CaptainCashPreview?, String>(
  (ref, String requestId) => ref.watch(captainRepositoryProvider).cashPreview(requestId),
);

final FutureProvider<List<CaptainLevel>> captainLevelsProvider =
    FutureProvider<List<CaptainLevel>>((ref) => ref.watch(captainRepositoryProvider).levels());

/// Live feed (DEBT-022): a realtime subscription when `realtime_enabled` is on,
/// otherwise the same 15-second polling the dashboard used to own. Screens call
/// `invalidate`/`.future` on it exactly as before.
final StreamProvider<List<RideRequest>> nearbyRequestsProvider =
    StreamProvider<List<RideRequest>>((ref) {
  final CaptainRepository repository = ref.watch(captainRepositoryProvider);
  Stream<List<RideRequest>> poll() async* {
    while (true) {
      yield await repository.nearbyRequests();
      await Future<void>.delayed(captainFeedPollInterval);
    }
  }

  if (!FeatureFlags.realtimeEnabled) return poll();
  return withPollFallback<List<RideRequest>>(repository.watchNearbyRequests(), poll);
});

final FutureProvider<List<RideRequest>> scheduledRequestsProvider =
    FutureProvider<List<RideRequest>>((ref) => ref.watch(captainRepositoryProvider).scheduledRequests());

final FutureProvider<Trip?> activeTripProvider =
    FutureProvider<Trip?>((ref) => ref.watch(captainRepositoryProvider).activeTrip());

/// «رحلاتي» — the finished trips behind the captain drawer row.
final FutureProvider<List<Trip>> completedTripsProvider =
    FutureProvider<List<Trip>>((ref) => ref.watch(captainRepositoryProvider).completedTrips());

final FutureProvider<List<({int stars, String? comment, DateTime? date, String? from})>>
    ratingsArchiveProvider = FutureProvider<
        List<({int stars, String? comment, DateTime? date, String? from})>>(
  (ref) => ref.watch(captainRepositoryProvider).ratings(),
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

/// Step 10: one aggregate per window, computed in the repository.
final FutureProviderFamily<CaptainStats, CaptainPeriod> captainStatsProvider =
    FutureProvider.family<CaptainStats, CaptainPeriod>(
  (ref, CaptainPeriod period) => ref.watch(captainRepositoryProvider).stats(period),
);

/// Commission base rate from `app_settings.pricing_rules` when the row exists
/// (DEBT-028), otherwise the shipped 10%. The level discount still comes from
/// the captain's level, exactly like `commission_rate_for()` in SQL.
final Provider<CommissionCalculator> commissionCalculatorProvider =
    Provider<CommissionCalculator>((ref) {
  final AppSettings settings =
      ref.watch(appSettingsProvider).valueOrNull ?? AppSettings.defaults;
  return CommissionCalculator(baseRate: settings.commissionRides);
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
    } catch (error) {
      state = previous;
      rethrow;
    }
  }
}

final StateNotifierProvider<CaptainAvailability, AsyncValue<bool>> captainAvailabilityProvider =
    StateNotifierProvider<CaptainAvailability, AsyncValue<bool>>(CaptainAvailability.new);
