import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/config/app_config.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/setup/data/edge_function_probe.dart';
import 'package:tawsellni/features/setup/presentation/diagnostics_screen.dart';
import 'package:tawsellni/features/setup/providers/setup_providers.dart';

const String _url = 'https://abcdefghijklmnopqrst.supabase.co';
const String _key = 'sb_publishable_abcdefghijklmnopqrst';

/// Answers each function name with a canned call, so no test opens a socket.
class _FakeProbe extends EdgeFunctionProbe {
  _FakeProbe(this.answers);

  final Map<String, EdgeFunctionCall> answers;
  final List<String> called = <String>[];
  final List<Map<String, dynamic>> payloads = <Map<String, dynamic>>[];

  @override
  Future<EdgeFunctionCall> call(String name, Map<String, dynamic> payload) async {
    called.add(name);
    payloads.add(payload);
    return answers[name] ??
        EdgeFunctionCall(
          name: name,
          endpoint: name,
          durationMs: 0,
          transportError: 'no fake for $name',
        );
  }
}

EdgeFunctionCall _call(String name, {int status = 200, String body = '{}'}) =>
    EdgeFunctionCall(
      name: name,
      endpoint: '$_url/functions/v1/$name',
      durationMs: 42,
      statusCode: status,
      body: body,
    );

Widget _app(_FakeProbe probe) => ProviderScope(
      overrides: <Override>[edgeFunctionProbeProvider.overrideWithValue(probe)],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: const Directionality(
          textDirection: TextDirection.rtl,
          child: DiagnosticsScreen(),
        ),
      ),
    );

void _useTallScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(1200, 4000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  setUp(() => AppConfig.applyRuntime(url: _url, anonKey: _key));
  tearDown(AppConfig.clearRuntime);

  testWidgets('shows the HTTP status and the untouched body', (WidgetTester tester) async {
    _useTallScreen(tester);
    final _FakeProbe probe = _FakeProbe(<String, EdgeFunctionCall>{
      'request-otp': _call(
        'request-otp',
        status: 401,
        body: '{"message":"Invalid JWT"}',
      ),
    });
    await tester.pumpWidget(_app(probe));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>(DiagnosticsScreen.screenKey)), findsOneWidget);
    expect(find.textContaining('abcdefghijklmnopqrst.supabase.co'), findsWidgets);

    await tester.enterText(
      find.byKey(const ValueKey<String>('diagnostics-phone-field')),
      '01012345678',
    );
    await tester.tap(find.byKey(const ValueKey<String>('diagnostics-run-request')));
    await tester.pumpAndSettle();

    expect(find.text('HTTP 401'), findsOneWidget);
    expect(find.textContaining('Invalid JWT'), findsOneWidget);
    expect(probe.payloads.single['phone'], '01012345678');
    expect(probe.payloads.single['channel'], 'whatsapp');
  });

  testWidgets('runs request-otp then verify-otp and carries the debug code over',
      (WidgetTester tester) async {
    _useTallScreen(tester);
    final _FakeProbe probe = _FakeProbe(<String, EdgeFunctionCall>{
      'request-otp': _call('request-otp', body: '{"ok":true,"debug_code":"4821"}'),
      'verify-otp': _call('verify-otp', body: '{"ok":true}'),
    });
    await tester.pumpWidget(_app(probe));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey<String>('diagnostics-phone-field')),
      '01012345678',
    );
    await tester.tap(find.byKey(const ValueKey<String>('diagnostics-run-both')));
    await tester.pumpAndSettle();

    expect(probe.called, <String>['request-otp', 'verify-otp']);
    expect(probe.payloads.last['code'], '4821');
    expect(find.text('HTTP 200'), findsNWidgets(2));
  });
}
