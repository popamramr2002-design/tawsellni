import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/resilience/circuit_breaker.dart';

/// F8.2 — open after five consecutive failures, fast-fail while open, one trial
/// after the timeout.
void main() {
  group('CircuitBreaker', () {
    test('opens after five consecutive failures', () async {
      DateTime now = DateTime.utc(2026, 1, 1);
      final CircuitBreaker breaker = CircuitBreaker(clock: () => now);
      for (int i = 0; i < 4; i++) {
        await expectLater(
          breaker.call<void>(() async => throw StateError('down')),
          throwsStateError,
        );
        expect(breaker.state, CircuitState.closed, reason: 'failure ${i + 1}');
      }
      await expectLater(
        breaker.call<void>(() async => throw StateError('down')),
        throwsStateError,
      );
      expect(breaker.state, CircuitState.open);
      expect(breaker.failures, 5);
    });

    test('while open, the action is never called', () async {
      DateTime now = DateTime.utc(2026, 1, 1);
      final CircuitBreaker breaker = CircuitBreaker(clock: () => now);
      for (int i = 0; i < 5; i++) {
        try {
          await breaker.call<void>(() async => throw StateError('down'));
        } catch (_) {}
      }
      int calls = 0;
      await expectLater(
        breaker.call<int>(() async {
          calls++;
          return 1;
        }),
        throwsA(isA<CircuitOpenException>()),
      );
      expect(calls, 0);
    });

    test('half-open after the timeout: one success closes it', () async {
      DateTime now = DateTime.utc(2026, 1, 1);
      final CircuitBreaker breaker = CircuitBreaker(clock: () => now);
      for (int i = 0; i < 5; i++) {
        try {
          await breaker.call<void>(() async => throw StateError('down'));
        } catch (_) {}
      }
      now = now.add(const Duration(seconds: 30));
      expect(breaker.state, CircuitState.halfOpen);
      expect(await breaker.call<int>(() async => 42), 42);
      expect(breaker.state, CircuitState.closed);
      expect(breaker.failures, 0);
    });

    test('half-open failure reopens immediately', () async {
      DateTime now = DateTime.utc(2026, 1, 1);
      final CircuitBreaker breaker = CircuitBreaker(clock: () => now);
      for (int i = 0; i < 5; i++) {
        try {
          await breaker.call<void>(() async => throw StateError('down'));
        } catch (_) {}
      }
      now = now.add(const Duration(seconds: 31));
      await expectLater(
        breaker.call<void>(() async => throw StateError('still down')),
        throwsStateError,
      );
      expect(breaker.state, CircuitState.open);

      // Manual reset (the banner's "إعادة المحاولة").
      breaker.reset();
      expect(breaker.state, CircuitState.closed);
      expect(await breaker.call<int>(() async => 1), 1);
    });
  });
}
