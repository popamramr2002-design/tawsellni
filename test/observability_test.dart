import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/observability/app_logger.dart';
import 'package:tawsellni/core/observability/sentry_config.dart';

/// F7 — the PII rule is the reason this layer exists, so it is what the tests
/// assert: phone numbers, e-mails, coordinates and tokens never reach a sink.
void main() {
  group('PII', () {
    test('the logger scrubs phones, e-mails and coordinates', () {
      final List<LogRecord> records = <LogRecord>[];
      AppLogger.sink = records.add;
      addTearDown(() => AppLogger.sink = null);

      AppLogger(minLevel: LogLevel.debug).error(
        'otp for +201012345678 at 30.04441,31.23571',
        data: <String, Object?>{
          'email': 'rider@example.com',
          'nested': <String, Object?>{'phone': '01012345678'},
          'price': 42,
        },
      );

      expect(records, hasLength(1));
      final String message = records.single.message;
      expect(message, isNot(contains('201012345678')));
      expect(message, isNot(contains('30.04441')));
      expect(message, contains('<phone>'));
      expect(message, contains('<coord>'));
      expect('${records.single.data['email']}', isNot(contains('example.com')));
      expect('${(records.single.data['nested']! as Map)['phone']}', contains('<phone>'));
      expect(records.single.data['price'], 42);
    });

    test('Sentry beforeSend scrubs nested events and keeps sample rates', () {
      final Map<String, Object?> event = SentryConfig.beforeSend(<String, Object?>{
        'message': 'failed for +201012345678',
        'extra': <String, Object?>{'email': 'a@b.co', 'lat': '30.04441'},
        'tags': <String, Object?>{'screen': 'tracking'},
      });
      final String encoded = '$event';
      expect(encoded, isNot(contains('201012345678')));
      expect(encoded, isNot(contains('a@b.co')));
      expect(encoded, isNot(contains('30.04441')));
      expect(encoded, contains('tracking'));
      expect(SentryConfig.tracesSampleRate, anyOf(0.1, 1.0));
      expect(SentryConfig.attachScreenshot, isFalse);
    });
  });
}
