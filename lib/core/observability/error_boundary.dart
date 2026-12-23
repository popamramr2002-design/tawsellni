import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import 'app_logger.dart';
import 'sentry_config.dart';

/// Last line of defence for build-time crashes (F7).
///
/// Flutter's default `ErrorWidget` is a grey box with red text; in release it is
/// empty. Replacing it means a widget that throws shows an Arabic message and a
/// way back, while the error is logged (scrubbed) and reported. Async errors are
/// caught by `runZonedGuarded` in `main` and routed to the same reporter.
class ErrorFallback extends StatelessWidget {
  const ErrorFallback({super.key, this.onRetry, this.reportId});

  static const String fallbackKey = 'error-fallback';

  final VoidCallback? onRetry;

  /// The code that ties this screen to the log line and the report of the same
  /// crash. Shown so a support conversation can start with a fact instead of a
  /// shrug; `null` only in previews and tests.
  final String? reportId;

  @override
  Widget build(BuildContext context) {
    // `AppColors.*` are getters, not constants: a widget that takes one cannot
    // be `const`, and the analyzer rejects it. Read it once here instead.
    final Color noteColor = AppColors.textSecondary;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        key: const ValueKey<String>(ErrorFallback.fallbackKey),
        padding: const EdgeInsets.all(AppSpacing.s24),
        color: AppColors.background,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(Icons.error_outline_rounded, size: 40, color: AppColors.danger),
            AppSpacing.h12,
            const Text('حدث خطأ غير متوقع', style: TextStyle(fontWeight: FontWeight.bold)),
            AppSpacing.h8,
            const Text('يمكنك المتابعة أو إعادة المحاولة.', textAlign: TextAlign.center),
            if (reportId != null) ...<Widget>[
              AppSpacing.h8,
              Text(
                'رقم البلاغ: $reportId',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: noteColor),
              ),
              Text(
                'اذكر الرقم ده لو كلّمت الدعم.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: noteColor),
              ),
            ],
            if (onRetry != null) ...<Widget>[
              AppSpacing.h12,
              OutlinedButton(onPressed: onRetry, child: const Text('إعادة المحاولة')),
            ],
          ],
        ),
      ),
    );
  }
}

class AppErrorBoundary {
  AppErrorBoundary._();

  static ErrorWidgetBuilder? _previousBuilder;
  static FlutterExceptionHandler? _previousHandler;
  static SentryTransport? _transport;

  static bool get installed => _previousBuilder != null;

  /// Installs the fallback. [captureGlobalErrors] also wraps
  /// `FlutterError.onError`; tests turn it off so the framework still reports
  /// the thrown error to the test runner.
  static void install({
    AppLogger? logger,
    SentryTransport? transport,
    bool captureGlobalErrors = true,
  }) {
    final AppLogger log = logger ?? AppLogger.instance;
    _transport = transport;
    _previousBuilder ??= ErrorWidget.builder;

    ErrorWidget.builder = (FlutterErrorDetails details) {
      final String reportId = newReportId();
      log.error(
        'widget_build_failed',
        data: <String, Object?>{'report_id': reportId},
        error: details.exception,
        stack: details.stack,
      );
      transport?.capture(details.exception, details.stack ?? StackTrace.current,
          context: <String, Object?>{'library': details.library, 'report_id': reportId});
      return ErrorFallback(reportId: reportId);
    };

    if (captureGlobalErrors && _previousHandler == null) {
      _previousHandler = FlutterError.onError;
      FlutterError.onError = (FlutterErrorDetails details) {
        final String reportId = newReportId();
        log.error(
          'flutter_error',
          data: <String, Object?>{'report_id': reportId},
          error: details.exception,
          stack: details.stack,
        );
        transport?.capture(details.exception, details.stack ?? StackTrace.current,
            context: <String, Object?>{'report_id': reportId});
        _previousHandler?.call(details);
      };
    }
  }

  /// Routes an uncaught asynchronous error through the same logger and reporter
  /// as a build error. `main` installs this as the `runZonedGuarded` handler, so
  /// a failed future that nobody awaited is not lost.
  static void reportAsync(Object error, StackTrace stack) {
    final String reportId = newReportId();
    AppLogger.instance.error(
      'uncaught_async',
      data: <String, Object?>{'report_id': reportId},
      error: error,
      stack: stack,
    );
    _transport?.capture(
      error,
      stack,
      context: <String, Object?>{'zone': 'root', 'report_id': reportId},
    );
  }

  static int _sequence = 0;

  /// A short code the person can read out, printed in the same line the log
  /// keeps, so the crash on the screen and the crash in the report are one
  /// thing. `E-` plus a base-36 timestamp plus a counter: unique enough per
  /// process, and short enough to say on the phone.
  static String newReportId() {
    final String stamp =
        DateTime.now().millisecondsSinceEpoch.toRadixString(36).toUpperCase();
    final String seq = (_sequence++ % 1296).toRadixString(36).toUpperCase().padLeft(2, '0');
    return 'E-$stamp-$seq';
  }

  /// Test-only: restores whatever was installed before.
  static void reset() {
    if (_previousBuilder != null) ErrorWidget.builder = _previousBuilder!;
    if (_previousHandler != null) FlutterError.onError = _previousHandler;
    _previousBuilder = null;
    _previousHandler = null;
    _transport = null;
  }
}
