import 'package:flutter/foundation.dart';

/// Small helpers that keep map parsing defensive: Supabase returns numeric columns as
/// num (or String for big numerics) and timestamps as ISO strings.
class Json {
  const Json._();

  static String str(Object? value, [String fallback = '']) {
    if (value == null) return fallback;
    if (value is String) return value;
    return value.toString();
  }

  static String? strOrNull(Object? value) {
    if (value == null) return null;
    final String text = value is String ? value : value.toString();
    return text.isEmpty ? null : text;
  }

  static double dbl(Object? value, [double fallback = 0]) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value) ?? fallback;
    return fallback;
  }

  /// A number the server may not have sent. Null stays null, because a missing
  /// coordinate is not the origin: `dbl` would turn it into 0 and put a pin in
  /// the Gulf of Guinea.
  static double? dblOrNull(Object? value) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value);
    return null;
  }

  static int integer(Object? value, [int fallback = 0]) {
    if (value is int) return value;
    if (value is num) return value.round();
    if (value is String) return int.tryParse(value) ?? fallback;
    return fallback;
  }

  static bool boolean(Object? value, [bool fallback = false]) {
    if (value is bool) return value;
    if (value is String) return value == 'true';
    if (value is num) return value != 0;
    return fallback;
  }

  static DateTime? dateOrNull(Object? value) {
    if (value == null) return null;
    if (value is DateTime) return value;
    return DateTime.tryParse(value.toString())?.toLocal();
  }

  static DateTime date(Object? value) => dateOrNull(value) ?? DateTime.now();

  static Map<String, dynamic> map(Object? value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) return value.map((key, val) => MapEntry(key.toString(), val));
    return <String, dynamic>{};
  }

  static List<Map<String, dynamic>> maps(Object? value) {
    if (value is List) return value.map(map).toList();
    return const <Map<String, dynamic>>[];
  }

  static List<String> strings(Object? value) {
    if (value is List) return value.map((e) => e.toString()).toList();
    return const <String>[];
  }
}

/// Parses an enum by name with a safe fallback.
T enumByName<T extends Enum>(List<T> values, Object? name, T fallback) {
  if (name == null) return fallback;
  final String raw = name.toString();
  for (final T value in values) {
    if (value.name == raw) return value;
  }
  recordUnknownValue('$T', raw, fallback.name);
  return fallback;
}

/// Values the app met but did not recognise, in debug builds only.
///
/// A silent fallback is how a cook whose role the app does not know ends up on
/// the rider home: no error, no crash, nobody finds out why. Production keeps
/// the fallback — a working screen beats a white one — but a debug build logs
/// the value here and `UnknownValuesBanner` puts it on screen, so the mistake
/// announces itself to whoever is building the feature.
///
/// Bounded on purpose: a parser inside a loop must not grow this forever.
final List<String> debugUnknownValues = <String>[];

const int kDebugUnknownValuesLimit = 20;

/// Notes a value that fell back, and says so out loud in a debug build.
void recordUnknownValue(String type, String value, String fellBackTo) {
  assert(() {
    final String message = 'unknown $type "$value" -> fell back to $fellBackTo';
    debugPrint('[parse] $message');
    if (debugUnknownValues.length < kDebugUnknownValuesLimit &&
        !debugUnknownValues.contains(message)) {
      debugUnknownValues.add(message);
    }
    return true;
  }());
}
