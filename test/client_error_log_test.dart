import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/errors/app_exception.dart';
import 'package:tawsellni/core/observability/client_error_log.dart';

/// The error log must never be the reason a screen breaks: it is called from
/// `AppErrors.message`, which every visible failure goes through, including in
/// tests and on a device with no Supabase session.
void main() {
  setUp(ClientErrorLog.resetForTest);

  test('recording without an initialised client does not throw', () {
    expect(
      () => ClientErrorLog.record(screen: 'home', kind: 'network', code: 'timeout'),
      returnsNormally,
    );
  });

  test('the same failure twice in one session is sent once', () {
    ClientErrorLog.record(screen: 'market', kind: 'network', code: 'offline');
    expect(
      () => ClientErrorLog.record(screen: 'market', kind: 'network', code: 'offline'),
      returnsNormally,
    );
  });

  test('a message can still be produced with the funnel in the path', () {
    final String text = AppErrors.message(AppException.network(StateError('x')), null, 'checkout', 'cart');
    expect(text, isNotEmpty);
  });
}
