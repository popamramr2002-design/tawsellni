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
  const ErrorFallback({super.key, this.onRetry});

  static const String fallbackKey = 'error-fallback';

  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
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
      log.error(
        'widget_build_failed',
        error: details.exception,
        stack: details.stack,
      );
      transport?.capture(details.exception, details.stack ?? StackTrace.current,
          context: <String, Object?>{'library': details.library});
      return const ErrorFallback();
    };

    if (captureGlobalErrors && _previousHandler == null) {
      _previousHandler = FlutterError.onError;
      FlutterError.onError = (FlutterErrorDetails details) {
        log.error('flutter_error', error: details.exception, stack: details.stack);
        transport?.capture(details.exception, details.stack ?? StackTrace.current);
        _previousHandler?.call(details);
      };
    }
  }

  /// Routes an uncaught asynchronous error through the same logger and reporter
  /// as a build error. `main` installs this as the `runZonedGuarded` handler, so
  /// a failed future that nobody awaited is not lost.
  static void reportAsync(Object error, StackTrace stack) {
    AppLogger.instance.error('uncaught_async', error: error, stack: stack);
    _transport?.capture(
      error,
      stack,
      context: const <String, Object?>{'zone': 'root'},
    );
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
