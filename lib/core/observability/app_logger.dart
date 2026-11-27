import 'package:flutter/foundation.dart';

/// Structured logging with a hard PII rule (F7).
///
/// Every message and every data value passes through [PiiScrubber] before it
/// reaches a sink, so a stray `log('otp for +201012345678')` cannot put a phone
/// number in the console, in Sentry or in a log drain. Tests assert the scrub,
/// which is the only way this stays true as call sites grow.
enum LogLevel { debug, info, warning, error }

class LogRecord {
  LogRecord({
    required this.level,
    required this.message,
    this.data = const <String, Object?>{},
    this.error,
    this.stack,
    required this.at,
  });

  final LogLevel level;
  final String message;
  final Map<String, Object?> data;
  final Object? error;
  final StackTrace? stack;
  final DateTime at;

  @override
  String toString() => '[${level.name}] $message${data.isEmpty ? '' : ' $data'}';
}

typedef LogSink = void Function(LogRecord record);

/// Redacts the four things this app must never log: phone numbers, e-mail
/// addresses, coordinates and bearer tokens.
class PiiScrubber {
  PiiScrubber._();

  static final RegExp _email = RegExp(r'[\w.+-]+@[\w-]+\.[\w.]+');
  static final RegExp _token = RegExp(r'eyJ[A-Za-z0-9_\-.]{10,}');
  // 01xxxxxxxxx, +20 1x xxx..., or any 10+ digit run with spaces/dashes.
  static final RegExp _phone = RegExp(r'(\+?\d[\d\s\-]{8,}\d)');
  // A decimal with 5+ fraction digits is a coordinate, not a price.
  static final RegExp _coordinate = RegExp(r'-?\b\d{1,3}\.\d{5,}\b');

  static String scrub(String input) {
    if (input.isEmpty) return input;
    return input
        .replaceAll(_token, '<token>')
        .replaceAll(_email, '<email>')
        .replaceAll(_phone, '<phone>')
        .replaceAll(_coordinate, '<coord>');
  }

  static Object? scrubValue(Object? value) {
    if (value is String) return scrub(value);
    if (value is num || value is bool || value == null) return value;
    if (value is Map) {
      return <String, Object?>{
        for (final MapEntry<Object?, Object?> entry in value.entries)
          '${entry.key}': scrubValue(entry.value),
      };
    }
    if (value is Iterable) return value.map(scrubValue).toList(growable: false);
    return scrub('$value');
  }
}

class AppLogger {
  AppLogger({LogLevel? minLevel})
      : minLevel = minLevel ?? (kReleaseMode ? LogLevel.warning : LogLevel.debug);

  static final AppLogger instance = AppLogger();

  /// Replaced by tests. Production leaves it null: logs go to `debugPrint`
  /// only, never to a file or a remote sink that would keep PII longer.
  static LogSink? sink;

  final LogLevel minLevel;

  void debug(String message, {Map<String, Object?> data = const <String, Object?>{}}) =>
      log(LogLevel.debug, message, data: data);
  void info(String message, {Map<String, Object?> data = const <String, Object?>{}}) =>
      log(LogLevel.info, message, data: data);
  void warning(
    String message, {
    Map<String, Object?> data = const <String, Object?>{},
    Object? error,
    StackTrace? stack,
  }) =>
      log(LogLevel.warning, message, data: data, error: error, stack: stack);
  void error(
    String message, {
    Map<String, Object?> data = const <String, Object?>{},
    Object? error,
    StackTrace? stack,
  }) =>
      log(LogLevel.error, message, data: data, error: error, stack: stack);

  void log(
    LogLevel level,
    String message, {
    Map<String, Object?> data = const <String, Object?>{},
    Object? error,
    StackTrace? stack,
  }) {
    if (level.index < minLevel.index) return;
    final LogRecord record = LogRecord(
      level: level,
      message: PiiScrubber.scrub(message),
      data: <String, Object?>{
        for (final MapEntry<String, Object?> entry in data.entries)
          entry.key: PiiScrubber.scrubValue(entry.value),
      },
      error: error == null ? null : PiiScrubber.scrub('$error'),
      stack: stack,
      at: DateTime.now().toUtc(),
    );
    final LogSink? override = sink;
    if (override != null) {
      override(record);
    } else {
      debugPrint(record.toString());
    }
  }
}
