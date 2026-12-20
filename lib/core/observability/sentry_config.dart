import 'package:flutter/foundation.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import 'app_logger.dart';

/// Sentry wiring (F7 / DEBT-037).
///
/// The DSN comes from `--dart-define=SENTRY_DSN=…`. When it is empty the app
/// stays on the no-op transport so demo builds and tests never try to send
/// events. When it is set, `initSentry` calls `SentryFlutter.init` with the
/// sample rates and PII scrubber below, and returns a live transport.
class SentryConfig {
  SentryConfig._();

  static const String dsn = String.fromEnvironment('SENTRY_DSN');

  static bool get enabled => dsn.trim().isNotEmpty;

  /// 10% of transactions in release, everything in debug.
  static double get tracesSampleRate => kReleaseMode ? 0.1 : 1.0;

  /// Screenshots can show a rider's home address, a phone number or a PIN.
  static const bool attachScreenshot = false;

  /// Map-based scrubber used by tests and by callers that build event maps.
  /// Applied to the event before it is sent: same scrubber as the logger.
  static Map<String, Object?> beforeSend(Map<String, Object?> event) {
    final Map<String, Object?> cleaned =
        Map<String, Object?>.from(PiiScrubber.scrubValue(event)! as Map);
    cleaned['tags'] = <String, Object?>{
      ...?(cleaned['tags'] as Map?)?.cast<String, Object?>(),
      'release_mode': kReleaseMode,
    };
    return cleaned;
  }

  /// SDK callback adapter: scrubs a [SentryEvent] in place and returns it.
  static SentryEvent? beforeSendEvent(SentryEvent event, Hint hint) {
    if (event.message != null) {
      event.message = SentryMessage(PiiScrubber.scrub(event.message!.formatted));
    }
    for (final SentryException ex in event.exceptions ?? <SentryException>[]) {
      if (ex.value != null) ex.value = PiiScrubber.scrub(ex.value!);
    }
    event.tags = <String, String>{
      ...?event.tags,
      'release_mode': kReleaseMode.toString(),
    };
    return event;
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

class SentryTransportImpl implements SentryTransport {
  const SentryTransportImpl();

  @override
  void capture(Object error, StackTrace stack, {Map<String, Object?>? context}) {
    Sentry.captureException(error, stackTrace: stack, withScope: (scope) {
      if (context != null) {
        for (final MapEntry<String, Object?> entry in context.entries) {
          scope.setExtra(entry.key, entry.value);
        }
      }
    });
  }
}

/// Initialises the reporter only when a DSN exists; returns whether it is live.
Future<SentryTransport> initSentry({SentryTransport? transport}) async {
  if (!SentryConfig.enabled) {
    AppLogger.instance.info('sentry_disabled_no_dsn');
    return const NoopSentryTransport();
  }
  await SentryFlutter.init((options) {
    options.dsn = SentryConfig.dsn;
    options.tracesSampleRate = SentryConfig.tracesSampleRate;
    options.attachScreenshot = SentryConfig.attachScreenshot;
    options.beforeSend = SentryConfig.beforeSendEvent;
  });
  AppLogger.instance.info(
    'sentry_enabled',
    data: <String, Object?>{'traces': SentryConfig.tracesSampleRate},
  );
  return transport ?? const SentryTransportImpl();
}

// Keep the old signature's Map-based helper for any callers/tests.
extension SentryConfigLegacy on SentryConfig {
  static Map<String, Object?> beforeSendMap(Map<String, Object?> event) {
    final Map<String, Object?> cleaned =
        Map<String, Object?>.from(PiiScrubber.scrubValue(event)! as Map);
    cleaned['tags'] = <String, Object?>{
      ...?(cleaned['tags'] as Map?)?.cast<String, Object?>(),
      'release_mode': kReleaseMode,
    };
    return cleaned;
  }
}