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

  /// The value, or null when the column is null — a coordinate that was never
  /// written must not arrive as a 0 that reads as a place off the coast of
  /// Ghana.
  static double? dblOrNull(Object? value) {
    if (value == null) return null;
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

  /// An integer that is genuinely absent when the column is null.
  ///
  /// [integer] answers 0 for a missing column, which is right for a count and
  /// wrong for anything where zero is a meaningful value of its own — a dish's
  /// preparation time is the case that made this necessary: 0 minutes would read
  /// as «instant» and pull an order's estimate down.
  static int? integerOrNull(Object? value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is num) return value.round();
    if (value is String) return int.tryParse(value);
    return null;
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

/// Parses an enum by the value it is *stored* as, with a safe fallback.
///
/// [enumByName] is right for a value that is spelled like the Dart name. It is
/// wrong for a role: `UserRole.deliveryAgent` is stored as `delivery_agent`, so
/// matching on `name` found nothing and fell back — and the fallback for a role
/// is `rider`, which turned an approved delivery-agent row into a second rider
/// on the account. Nothing threw; the role simply was not there.
///
/// [apiValueOf] is passed in rather than reached through `dynamic` so the call
/// site stays typed, and so an enum without an api value cannot use this by
/// accident.
T enumByApiValue<T extends Enum>(
  List<T> values,
  Object? apiValue,
  T fallback, {
  required String Function(T value) apiValueOf,
}) {
  if (apiValue == null) return fallback;
  final String raw = apiValue.toString();
  for (final T value in values) {
    if (apiValueOf(value) == raw) return value;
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
