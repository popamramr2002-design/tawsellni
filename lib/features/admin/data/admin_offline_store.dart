import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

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
    try { return decoder(jsonDecode(s)); } catch (_) { return null; }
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
    for (final s in list) { try { out.add(Map<String, dynamic>.from(jsonDecode(s) as Map)); } catch (_) {} }
    return out;
  }
  Future<void> clearQueue() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_queueKey);
  }
}
