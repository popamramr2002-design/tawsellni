import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/observability/app_logger.dart';

class AdminOfflineStore {
  static const String _cachePrefix = 'admin_cache_';
  static const String _queueKey = 'admin_mutation_queue';
  Future<void> cache(String key, Object? value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('$_cachePrefix$key', jsonEncode(value));
  }
  Future<T?> readCache<T>(String key, T Function(dynamic) decoder) async {
    final prefs = await SharedPreferences.getInstance();
    final s = prefs.getString('$_cachePrefix$key');
    if (s == null || s.isEmpty) return null;
    try {
      return decoder(jsonDecode(s));
    } catch (error, stack) {
      AppLogger.instance.error('admin_cache_decode_failed', error: error, stack: stack);
      return null;
    }
  }
  Future<void> enqueue(Map<String, dynamic> m) async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_queueKey) ?? <String>[];
    list.add(jsonEncode(m));
    await prefs.setStringList(_queueKey, list);
  }
  Future<List<Map<String, dynamic>>> dequeueAll() async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_queueKey) ?? <String>[];
    final out = <Map<String, dynamic>>[];
    int dropped = 0;
    for (final s in list) {
      try {
        out.add(Map<String, dynamic>.from(jsonDecode(s) as Map));
      } catch (error, stack) {
        // An action queued while the panel was offline must not disappear
        // without a trace: it is work someone did. It cannot be replayed if it
        // cannot be decoded, so it is counted and logged instead of dropped in
        // silence.
        dropped++;
        AppLogger.instance.error('admin_queued_action_dropped', error: error, stack: stack);
      }
    }
    if (dropped > 0) {
      AppLogger.instance.warning(
        'admin_queued_actions_skipped',
        data: <String, Object?>{'dropped': dropped, 'kept': out.length},
      );
    }
    return out;
  }
  Future<void> clearQueue() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_queueKey);
  }
}
