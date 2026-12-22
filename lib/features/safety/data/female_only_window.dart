import 'package:material_ui/material_ui.dart';

/// When «سائقات فقط» applies (0076).
///
/// Three states, and only three, because the database only understands three:
///
///   * [FemaleOnlyMode.off] — `female_driver_only = false`;
///   * [FemaleOnlyMode.always] — `female_driver_only = true` and no window;
///   * [FemaleOnlyMode.afterTime] — `female_driver_only = true` plus a daily
///     window in [timezone].
///
/// The database decides whether the window is open (`female_only_now()`); the
/// [isActiveAt] helper here exists so the screen can *describe* the setting in
/// words ("شغال دلوقتي") without pretending to be the rule. Nothing in the app
/// gates a captain on this value.
@immutable
class FemaleOnlyWindow {
  const FemaleOnlyWindow({
    required this.mode,
    this.fromMinutes = defaultFrom,
    this.toMinutes = defaultTo,
    this.timezone = defaultTimezone,
  });

  final FemaleOnlyMode mode;

  /// Minutes after midnight the window opens. Only read when [mode] is
  /// [FemaleOnlyMode.afterTime].
  final int fromMinutes;

  /// Minutes after midnight the window closes (exclusive). A value below
  /// [fromMinutes] means the window crosses midnight.
  final int toMinutes;

  /// IANA zone the window is read in — the rider's own, not the server's.
  final String timezone;

  /// Suggested start for a night window. A starting point for the picker, not a
  /// rule: whatever she saves is what the database reads.
  static const int defaultFrom = 21 * 60;
  static const int defaultTo = 6 * 60;
  static const String defaultTimezone = 'Africa/Cairo';

  static const FemaleOnlyWindow off = FemaleOnlyWindow(mode: FemaleOnlyMode.off);
  static const FemaleOnlyWindow always = FemaleOnlyWindow(mode: FemaleOnlyMode.always);

  bool get isOn => mode != FemaleOnlyMode.off;

  /// What the row in `user_safety_settings` should hold. Written as one document
  /// so the boolean and the window can never disagree.
  Map<String, dynamic> toColumns() => <String, dynamic>{
        'female_driver_only': isOn,
        'female_only_from': mode == FemaleOnlyMode.afterTime ? formatMinutes(fromMinutes) : null,
        'female_only_to': mode == FemaleOnlyMode.afterTime ? formatMinutes(toMinutes) : null,
        'female_only_timezone': timezone,
      };

  /// Tolerant parser: anything missing or malformed lands on a state that cannot
  /// widen a ride by accident — a broken row means "off", never "always".
  factory FemaleOnlyWindow.fromRow(Map<String, dynamic> row) {
    final bool on = row['female_driver_only'] == true;
    if (!on) return off;

    final int? from = parseMinutes(row['female_only_from']);
    if (from == null) return always;

    return FemaleOnlyWindow(
      mode: FemaleOnlyMode.afterTime,
      fromMinutes: from,
      toMinutes: parseMinutes(row['female_only_to']) ?? defaultTo,
      timezone: _zone(row['female_only_timezone']),
    );
  }

  FemaleOnlyWindow copyWith({
    FemaleOnlyMode? mode,
    int? fromMinutes,
    int? toMinutes,
    String? timezone,
  }) =>
      FemaleOnlyWindow(
        mode: mode ?? this.mode,
        fromMinutes: fromMinutes ?? this.fromMinutes,
        toMinutes: toMinutes ?? this.toMinutes,
        timezone: timezone ?? this.timezone,
      );

  /// Display only — see the class comment. `null` when the window is off.
  bool? isActiveAt(DateTime local) {
    switch (mode) {
      case FemaleOnlyMode.off:
        return false;
      case FemaleOnlyMode.always:
        return true;
      case FemaleOnlyMode.afterTime:
        final int now = local.hour * 60 + local.minute;
        if (fromMinutes == toMinutes) return true;
        if (fromMinutes < toMinutes) return now >= fromMinutes && now < toMinutes;
        return now >= fromMinutes || now < toMinutes;
    }
  }

  /// `null` when the window is on but has no times (i.e. [FemaleOnlyMode.always]).
  String? get windowLabel =>
      mode == FemaleOnlyMode.afterTime ? '${formatMinutes(fromMinutes)} – ${formatMinutes(toMinutes)}' : null;

  /// Postgres hands a `time` column back as `HH:mm:ss`; the app only needs the
  /// first two fields, and tolerates a `HH:mm` or a `TimeOfDay`-shaped string.
  static int? parseMinutes(Object? raw) {
    if (raw == null) return null;
    if (raw is int) return raw.clamp(0, 24 * 60);
    final String text = raw.toString().trim();
    final List<String> parts = text.split(':');
    if (parts.length < 2) return null;
    final int? hour = int.tryParse(parts[0]);
    final int? minute = int.tryParse(parts[1]);
    if (hour == null || minute == null) return null;
    if (hour < 0 || hour > 23 || minute < 0 || minute > 59) return null;
    return hour * 60 + minute;
  }

  static String formatMinutes(int minutes) {
    final int clamped = minutes.clamp(0, 24 * 60 - 1);
    final String hh = (clamped ~/ 60).toString().padLeft(2, '0');
    final String mm = (clamped % 60).toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  static String _zone(Object? raw) {
    final String text = raw == null ? '' : raw.toString().trim();
    return text.isEmpty ? defaultTimezone : text;
  }

  @override
  bool operator ==(Object other) =>
      other is FemaleOnlyWindow &&
      other.mode == mode &&
      other.fromMinutes == fromMinutes &&
      other.toMinutes == toMinutes &&
      other.timezone == timezone;

  @override
  int get hashCode => Object.hash(mode, fromMinutes, toMinutes, timezone);

  @override
  String toString() => 'FemaleOnlyWindow($mode, $windowLabel, $timezone)';
}

enum FemaleOnlyMode { off, always, afterTime }
