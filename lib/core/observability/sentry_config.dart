import 'package:flutter/foundation.dart';

import 'app_logger.dart';

/// Sentry wiring without the SDK dependency (F7 / DEBT-037).
///
/// The project has no DSN yet, and adding `sentry_flutter` before there is a
/// project to send to would add a native dependency plus a startup path that
/// nobody can verify. Everything that does not need the package lives here — the
/// DSN comes from `--dart-define=SENTRY_DSN=…`, sample rates follow the build
/// mode, and [beforeSend] scrubs PII before any event leaves the device.
///
/// When the DSN exists, the SDK init is three lines:
/// `await SentryFlutter.init((o) { o.dsn = SentryConfig.dsn;
/// o.tracesSampleRate = SentryConfig.tracesSampleRate;
/// o.beforeSend = (e, h) => SentryConfig.beforeSend(e.toJson(), h) as …; });`
/// with an adapter implementing [SentryTransport]. No call site changes.
class SentryConfig {
  SentryConfig._();

  /// Empty in this repository until the DSN is provided (DEBT-037).
  static const String dsn = String.fromEnvironment('SENTRY_DSN');

  static bool get enabled => dsn.trim().isNotEmpty;

  /// 10% of transactions in release, everything in debug.
  static double get tracesSampleRate => kReleaseMode ? 0.1 : 1.0;

  /// Screenshots can show a rider's home address, a phone number or a PIN.
  static const bool attachScreenshot = false;

  /// Applied to the event map before it is sent: same scrubber as the logger.
  static Map<String, Object?> beforeSend(Map<String, Object?> event) {
    final Map<String, Object?> cleaned =
        Map<String, Object?>.from(PiiScrubber.scrubValue(event)! as Map);
    cleaned['tags'] = <String, Object?>{
      ...?(cleaned['tags'] as Map?)?.cast<String, Object?>(),
      'release_mode': kReleaseMode,
    };
    return cleaned;
  }
}

/// What an error reporter must do. The real adapter wraps `Sentry.capture…`;
/// the no-op keeps demo builds and tests free of an unconfigured SDK.
abstract class SentryTransport {
  void capture(Object error, StackTrace stack, {Map<String, Object?>? context});
}

class NoopSentryTransport implements SentryTransport {
  const NoopSentryTransport();

  @override
  void capture(Object error, StackTrace stack, {Map<String, Object?>? context}) {}
}

/// Initialises the reporter only when a DSN exists; returns whether it is live.
SentryTransport initSentry({SentryTransport? transport}) {
  if (!SentryConfig.enabled) {
    AppLogger.instance.info('sentry_disabled_no_dsn');
    return const NoopSentryTransport();
  }
  final SentryTransport live = transport ?? const NoopSentryTransport();
  AppLogger.instance.info(
    'sentry_enabled',
    data: <String, Object?>{'traces': SentryConfig.tracesSampleRate},
  );
  return live;
}
