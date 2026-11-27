import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/config/app_config.dart';
import 'package:tawsellni/core/config/project_config_store.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/setup/data/backend_connector.dart';
import 'package:tawsellni/features/setup/data/project_probe.dart';
import 'package:tawsellni/features/setup/domain/project_credentials.dart';
import 'package:tawsellni/features/setup/presentation/connect_project_screen.dart';
import 'package:tawsellni/features/setup/providers/setup_providers.dart';

const String _url = 'https://abcdefghijklmnopqrst.supabase.co';
const String _key = 'sb_publishable_abcdefghijklmnopqrst';

String _serviceRoleJwt() {
  String segment(Map<String, Object?> value) =>
      base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
  return '${segment(<String, Object?>{'alg': 'HS256'})}'
      '.${segment(<String, Object?>{'role': 'service_role'})}'
      '.signature';
}

class _FakeConnector implements BackendConnector {
  _FakeConnector({this.outcome, this.throws = false});

  final ConnectOutcome? outcome;
  final bool throws;
  ProjectCredentials? last;
  bool disconnected = false;

  @override
  ProjectConfig? current() =>
      AppConfig.hasSupabase ? ProjectConfig(url: AppConfig.supabaseUrl, anonKey: AppConfig.supabaseAnonKey) : null;

  @override
  Future<ConnectOutcome> connect(ProjectCredentials credentials) async {
    last = credentials;
    if (throws) throw const BackendConnectException('رفض SDK الاتصال');
    final ConnectOutcome result = outcome ??
        const ConnectOutcome(
          probe: ProbeResult(
            status: ProbeStatus.ok,
            message: 'اتصال ناجح — 2 خدمة متاحة',
            serviceCount: 2,
            statusCode: 200,
          ),
          connected: true,
        );
    if (result.connected) {
      AppConfig.applyRuntime(url: credentials.url, anonKey: credentials.anonKey);
    }
    return result;
  }

  @override
  Future<void> disconnect() async {
    disconnected = true;
    AppConfig.clearRuntime();
  }
}

Widget _app(_FakeConnector connector) => ProviderScope(
      overrides: <Override>[backendConnectorProvider.overrideWithValue(connector)],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: const Directionality(
          textDirection: TextDirection.rtl,
          child: ConnectProjectScreen(),
        ),
      ),
    );

void _useTallScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(1200, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  setUp(AppConfig.clearRuntime);
  tearDown(AppConfig.clearRuntime);

  testWidgets('opens in demo mode with the URL and key fields', (WidgetTester tester) async {
    _useTallScreen(tester);
    await tester.pumpWidget(_app(_FakeConnector()));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>(ConnectProjectScreen.screenKey)), findsOneWidget);
    expect(find.text('وضع الديمو'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('connect-url-field')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('connect-key-field')), findsOneWidget);
    expect(find.text('حفظ وربط المشروع'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('connect-disconnect-button')), findsNothing);
  });

  testWidgets('refuses the dashboard URL before calling the connector', (WidgetTester tester) async {
    _useTallScreen(tester);
    final _FakeConnector connector = _FakeConnector();
    await tester.pumpWidget(_app(connector));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey<String>('connect-url-field')),
      'https://supabase.com/dashboard/project/abcdefghij',
    );
    await tester.enterText(find.byKey(const ValueKey<String>('connect-key-field')), _key);
    await tester.tap(find.byKey(const ValueKey<String>('connect-save-button')));
    await tester.pump();

    expect(find.byKey(const ValueKey<String>('connect-error')), findsOneWidget);
    expect(find.textContaining('رابط اللوحة'), findsOneWidget);
    expect(connector.last, isNull);
    expect(AppConfig.hasSupabase, isFalse);
  });

  testWidgets('refuses a service_role key', (WidgetTester tester) async {
    _useTallScreen(tester);
    final _FakeConnector connector = _FakeConnector();
    await tester.pumpWidget(_app(connector));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const ValueKey<String>('connect-url-field')), _url);
    await tester.enterText(
      find.byKey(const ValueKey<String>('connect-key-field')),
      _serviceRoleJwt(),
    );
    await tester.tap(find.byKey(const ValueKey<String>('connect-save-button')));
    await tester.pump();

    expect(
      tester.widget<Text>(find.byKey(const ValueKey<String>('connect-error'))).data,
      contains('service_role'),
    );
    expect(connector.last, isNull);
  });

  testWidgets('saves a valid project, reports success and shows it as active',
      (WidgetTester tester) async {
    _useTallScreen(tester);
    final _FakeConnector connector = _FakeConnector();
    await tester.pumpWidget(_app(connector));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const ValueKey<String>('connect-url-field')), _url);
    await tester.enterText(find.byKey(const ValueKey<String>('connect-key-field')), _key);
    await tester.tap(find.byKey(const ValueKey<String>('connect-save-button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(connector.last?.url, _url);
    expect(connector.last?.anonKey, _key);
    expect(AppConfig.hasSupabase, isTrue);
    expect(find.textContaining('تم ربط المشروع'), findsOneWidget);
    expect(find.text('متصل بالمشروع'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('connect-disconnect-button')), findsOneWidget);

    // Let the snackbar timer expire so the test ends with no pending timers.
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a rejected key keeps the app in demo mode and shows the reason',
      (WidgetTester tester) async {
    _useTallScreen(tester);
    final _FakeConnector connector = _FakeConnector(
      outcome: const ConnectOutcome(
        probe: ProbeResult(
          status: ProbeStatus.unauthorized,
          message: 'المفتاح مرفوض (401). تأكد أنه anon/publishable لنفس المشروع',
          statusCode: 401,
        ),
        connected: false,
      ),
    );
    await tester.pumpWidget(_app(connector));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const ValueKey<String>('connect-url-field')), _url);
    await tester.enterText(find.byKey(const ValueKey<String>('connect-key-field')), _key);
    await tester.tap(find.byKey(const ValueKey<String>('connect-save-button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(connector.last, isNotNull);
    expect(AppConfig.hasSupabase, isFalse);
    expect(find.byKey(const ValueKey<String>('connect-probe-status')), findsOneWidget);
    expect(find.textContaining('401'), findsWidgets);
    expect(find.text('وضع الديمو'), findsOneWidget);
  });

  testWidgets('SDK failures surface as an error, not a crash', (WidgetTester tester) async {
    _useTallScreen(tester);
    await tester.pumpWidget(_app(_FakeConnector(throws: true)));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const ValueKey<String>('connect-url-field')), _url);
    await tester.enterText(find.byKey(const ValueKey<String>('connect-key-field')), _key);
    await tester.tap(find.byKey(const ValueKey<String>('connect-save-button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.textContaining('رفض SDK الاتصال'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('disconnecting returns the app to demo mode after confirmation',
      (WidgetTester tester) async {
    _useTallScreen(tester);
    AppConfig.applyRuntime(url: _url, anonKey: _key);
    final _FakeConnector connector = _FakeConnector();
    await tester.pumpWidget(_app(connector));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('connect-disconnect-button')));
    await tester.pumpAndSettle();
    expect(find.text('فصل المشروع'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('connect-disconnect-confirm')));
    await tester.pumpAndSettle();

    expect(connector.disconnected, isTrue);
    expect(AppConfig.hasSupabase, isFalse);
    expect(find.text('وضع الديمو'), findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
  });
}
