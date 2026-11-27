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

  @override
  Future<SafetySettings> load() async {
    try {
      final Map<String, dynamic>? row = await _client
          .from(_table)
          .select()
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
  Stream<SafetySettings> watch() async* {
    yield await load();
    try {
      final Stream<List<Map<String, dynamic>>> rows =
          _client.from(_table).stream(primaryKey: <String>['user_id']).eq('user_id', _userId);
      yield* rows.map(
        (List<Map<String, dynamic>> list) =>
            list.isEmpty ? SafetySettings.defaults() : SafetySettings.fromJson(Json.map(list.first)),
      );
    } catch (_) {
      // Realtime unavailable (offline, RLS, project not configured): the value
      // loaded above stays authoritative for this session.
    }
  }
}
