import 'safety_settings.dart';

/// Contract for reading and writing the rider's safety preferences.
///
/// Every method is async and throws [SafetyException] on failure; the UI never
/// sees a raw transport error.
abstract class SafetyRepository {
  /// Current preferences. A user with no row yet gets [SafetySettings.defaults].
  Future<SafetySettings> load();

  /// Persists the whole document (one row per user, every column at once).
  Future<void> save(SafetySettings settings);

  /// Live view used by `safetySettingsProvider`: the stored settings first, then
  /// any remote change. Implementations must not throw from the stream — a broken
  /// connection keeps the last value instead.
  Stream<SafetySettings> watch();

  /// How many captains around [lat]/[lng] could take a ride right now.
  ///
  /// [femaleOnly] is the rider's `female_driver_only` switch: with it on, only
  /// female-verified captains count, which is exactly who
  /// `captain_accept_request` will let accept (0043). The booking screen asks
  /// *before* the request exists so a rider is never left searching with nobody
  /// able to take the ride. Failures return `null` — an unknown count must not
  /// stop a booking.
  Future<int?> countEligibleCaptains({
    required double lat,
    required double lng,
    required bool femaleOnly,
  });
}
