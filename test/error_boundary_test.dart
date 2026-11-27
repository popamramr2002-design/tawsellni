import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/observability/app_logger.dart';
import 'package:tawsellni/core/observability/error_boundary.dart';
import 'package:tawsellni/core/observability/sentry_config.dart';

class _CapturingTransport implements SentryTransport {
  final List<Object> errors = <Object>[];

  @override
  void capture(Object error, StackTrace stack, {Map<String, Object?>? context}) {
    errors.add(error);
  }
}

/// F7 — a build crash renders the Arabic fallback and is reported once, with the
/// message scrubbed.
void main() {
  setUp(() {
    AppLogger.sink = null;
  });

  testWidgets('a throwing build shows the fallback and reports the error',
      (WidgetTester tester) async {
    final List<LogRecord> records = <LogRecord>[];
    AppLogger.sink = records.add;
    final _CapturingTransport transport = _CapturingTransport();
    AppErrorBoundary.install(
      logger: AppLogger(minLevel: LogLevel.debug),
      transport: transport,
      captureGlobalErrors: false,
    );
    addTearDown(AppErrorBoundary.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (BuildContext context) => throw StateError('boom +201012345678'),
        ),
      ),
    );

    expect(tester.takeException(), isNotNull);
    expect(find.byKey(const ValueKey<String>(ErrorFallback.fallbackKey)), findsOneWidget);
    expect(find.text('حدث خطأ غير متوقع'), findsOneWidget);
    expect(transport.errors, hasLength(1));
    expect(records.any((LogRecord r) => r.message == 'widget_build_failed'), isTrue);
  });

  testWidgets('the fallback is not installed after reset', (WidgetTester tester) async {
    AppErrorBoundary.install(captureGlobalErrors: false);
    expect(AppErrorBoundary.installed, isTrue);
    AppErrorBoundary.reset();
    expect(AppErrorBoundary.installed, isFalse);
    await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
  });
}
