import 'package:supabase_flutter/supabase_flutter.dart';

import 'app_settings.dart';

/// Loads the public `app_settings` rows once and caches them in memory.
/// Falls back to [AppSettings.defaults] on any failure.
class AppSettingsRepository {
  AppSettingsRepository({SupabaseClient? client}) : _client = client;

  final SupabaseClient? _client;
  AppSettings? _cached;
  DateTime? _cachedAt;

  Future<AppSettings> load({bool force = false}) async {
    if (!force && _cached != null && _cachedAt != null &&
        DateTime.now().difference(_cachedAt!) < const Duration(minutes: 5)) {
      return _cached!;
    }
    final SupabaseClient? client = _client;
    if (client == null) {
      _cached = AppSettings.defaults;
      _cachedAt = DateTime.now();
      return _cached!;
    }
    try {
      final List<dynamic> rows = await client.rpc('get_public_settings') as List<dynamic>;
      final List<Map<String, dynamic>> typed =
          rows.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      _cached = AppSettings.fromRows(typed);
    } catch (_) {
      _cached = AppSettings.defaults;
    }
    _cachedAt = DateTime.now();
    return _cached!;
  }

  void invalidate() {
    _cached = null;
    _cachedAt = null;
  }
}
