import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/utils/json_utils.dart';
import 'safety_exception.dart';
import 'safety_repository.dart';
import 'safety_settings.dart';

/// Supabase implementation: one row per user in `user_safety_settings` (0024),
/// guarded by the owner-only RLS policies of that migration.
class SupabaseSafetyRepository implements SafetyRepository {
  const SupabaseSafetyRepository({required SupabaseClient client, required String userId})
      : _client = client,
        _userId = userId;

  final SupabaseClient _client;
  final String _userId;

  static const String _table = 'user_safety_settings';

  /// Explicit column list (DEBT-042) — shared const per table.
  static const String _safetyColumns =
      'user_id, share_trip_link, share_live_location, notify_trusted_contacts, '
      'auto_call_emergency, hide_phone_number, require_ride_pin, record_audio, '
      'night_safety_checks, verified_captains_only, female_driver_only, share_eta, '
      'sos_on_route_deviation, emergency_contacts, updated_at';

  @override
  Future<SafetySettings> load() async {
    try {
      final Map<String, dynamic>? row = await _client
          .from(_table)
          .select(_safetyColumns)
          .eq('user_id', _userId)
          .maybeSingle();
      if (row == null) return SafetySettings.defaults();
      return SafetySettings.fromJson(Json.map(row));
    } catch (error) {
      throw SafetyException.load(error);
    }
  }

  @override
  Future<void> save(SafetySettings settings) async {
    try {
      await _client.from(_table).upsert(
            <String, dynamic>{
              'user_id': _userId,
              ...settings.toJson(),
              'updated_at': DateTime.now().toUtc().toIso8601String(),
            },
            onConflict: 'user_id',
          );
    } catch (error) {
      throw SafetyException.save(error);
    }
  }

  @override
  Future<int?> countEligibleCaptains({
    required double lat,
    required double lng,
    required bool femaleOnly,
  }) async {
    try {
      final Object? count = await _client.rpc<dynamic>(
        'count_eligible_captains',
        params: <String, dynamic>{
          'p_lat': lat,
          'p_lng': lng,
          'p_female_only': femaleOnly,
        },
      );
      return count is int ? count : int.tryParse('$count');
    } catch (_) {
      // A count is advisory (see the interface): never block a booking on it.
      return null;
    }
  }

  @override
  Stream<SafetySettings> watch() async* {
    yield await load();
    // Live updates. A realtime failure must never take away the row the read
    // above just returned: the channel authenticates with the session token, and
    // a token that expired while the app was closed is refused on join
    // (`JwtSignatureError`) even though the REST read succeeded with a refreshed
    // one. `yield*` forwards a stream error instead of throwing it at a `try`,
    // which is why the catch that used to be here never fired and the error
    // reached the screen — the contact appeared, then vanished, under a sentence
    // about the connection.
    yield* liveSettings(
      _client.from(_table).stream(primaryKey: <String>['user_id']).eq('user_id', _userId),
    );
  }

  /// Rows to settings, with a realtime failure swallowed.
  ///
  /// Public so a test can prove the thing that went wrong in the field: an
  /// error from the channel arrives *after* a successful value, and must leave
  /// that value on screen instead of replacing it.
  static Stream<SafetySettings> liveSettings(Stream<List<Map<String, dynamic>>> rows) {
    return rows
        .map(
          (List<Map<String, dynamic>> list) => list.isEmpty
              ? SafetySettings.defaults()
              : SafetySettings.fromJson(Json.map(list.first)),
        )
        .handleError((Object _) {
          // Keep what is already on screen; the next event, or the next open of
          // the screen, catches up.
        });
  }
}
