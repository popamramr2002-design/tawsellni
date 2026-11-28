import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'safety_repository.dart';
import 'safety_settings.dart';

/// In-memory + `SharedPreferences` implementation used whenever the app runs
/// without Supabase credentials (`AppConfig.demoMode`).
///
/// State is kept per user id and also written to the device so a preference
/// survives closing and reopening the app in demo mode (see `tech_debt.md`
/// DEBT-006: it is device-local, not a server row).
class DemoSafetyRepository implements SafetyRepository {
  DemoSafetyRepository({
    required this.userId,
    this.latency = const Duration(milliseconds: 200),
    SafetySettings? seed,
  }) : _seed = seed;

  final String userId;

  /// Simulates the network so optimistic updates and the debounce are visible.
  final Duration latency;

  final SafetySettings? _seed;

  static const String _prefsPrefix = 'safety_settings_demo_';
  static const String _prefsVersion = '1';

  /// Survives provider rebuilds and screen navigation inside one process.
  static final Map<String, SafetySettings> _memory = <String, SafetySettings>{};
  static final Map<String, StreamController<SafetySettings>> _streams =
      <String, StreamController<SafetySettings>>{};

  /// Clears the process-level cache (tests only).
  static void resetForTests() {
    _memory.clear();
    for (final StreamController<SafetySettings> controller in _streams.values) {
      controller.close();
    }
    _streams.clear();
  }

  static StreamController<SafetySettings> _streamFor(String uid) =>
      _streams.putIfAbsent(uid, () => StreamController<SafetySettings>.broadcast());

  @override
  Future<SafetySettings> load() async {
    final SafetySettings? cached = _memory[userId];
    if (cached != null) return cached;

    final SafetySettings? stored = await _read();
    final SafetySettings resolved = stored ?? _seed ?? _demoSeed();
    _memory[userId] = resolved;
    return resolved;
  }

  @override
  Future<void> save(SafetySettings settings) async {
    if (latency > Duration.zero) await Future<void>.delayed(latency);
    final SafetySettings stamped = settings.copyWith(updatedAt: DateTime.now());
    _memory[userId] = stamped;
    await _write(stamped);
    _emit(stamped);
  }

  @override
  Future<int?> countEligibleCaptains({
    required double lat,
    required double lng,
    required bool femaleOnly,
  }) async {
    if (latency > Duration.zero) await Future<void>.delayed(latency);
    // The demo fleet mirrors the seeded captain profiles: two captains online,
    // one of them female-verified — so "سائقة متاحة" is reviewable, and the
    // "لا سائقات" banner still has a state to show (a female-only search after
    // the verified captain is offline is simulated by the widget test's provider
    // override rather than a magic toggle here).
    return femaleOnly ? 1 : 2;
  }

  @override
  Stream<SafetySettings> watch() async* {
    yield await load();
    yield* _streamFor(userId).stream;
  }

  void _emit(SafetySettings settings) {
    final StreamController<SafetySettings> controller = _streamFor(userId);
    if (!controller.isClosed) controller.add(settings);
  }

  Future<SafetySettings?> _read() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? raw = prefs.getString('$_prefsPrefix$userId$_prefsVersion');
      if (raw == null || raw.isEmpty) return null;
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return SafetySettings.fromJson(
        decoded.map((Object? key, Object? value) => MapEntry<String, dynamic>('$key', value)),
      );
    } catch (_) {
      // No plugin (pure unit test) or a corrupt entry: fall back to the seed.
      return null;
    }
  }

  Future<void> _write(SafetySettings settings) async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString('$_prefsPrefix$userId$_prefsVersion', jsonEncode(settings.toJson()));
    } catch (_) {
      // Unavailable storage must not fail the save; memory keeps the value.
    }
  }

  /// The demo account starts with three trusted contacts, so the Safety screen
  /// and the contacts editor are reviewable without any input.
  SafetySettings _demoSeed() => SafetySettings.defaults().copyWith(
        contacts: const <EmergencyContact>[
          EmergencyContact(name: 'منى أحمد', phone: '01012345678', relation: 'الزوجة'),
          EmergencyContact(name: 'خالد محمود', phone: '01198765432', relation: 'الأخ'),
          EmergencyContact(name: 'سارة محمد', phone: '01234567890', relation: 'الصديقة'),
        ],
      );
}
