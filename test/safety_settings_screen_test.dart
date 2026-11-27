import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:tawsellni/core/router/routes.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/safety/data/safety_settings.dart';
import 'package:tawsellni/features/safety/providers/safety_providers.dart';
import 'package:tawsellni/features/safety/safety_routes.dart';
import 'package:tawsellni/features/safety/screens/emergency_contacts_screen.dart';
import 'package:tawsellni/features/safety/screens/safety_settings_screen.dart';

import 'safety_test_doubles.dart';

/// Phase A — Step 4: the `/settings/safety` screen.
void main() {
  late FakeSafetyRepository repository;

  setUp(() {
    repository = FakeSafetyRepository(initial: settingsWithContacts());
  });

  tearDown(() async {
    await repository.close();
  });

  Widget routerApp() => ProviderScope(
        overrides: <Override>[safetyRepositoryProvider.overrideWithValue(repository)],
        child: MaterialApp.router(
          theme: AppTheme.light(),
          routerConfig: GoRouter(
            initialLocation: AppRoutes.safetySettings,
            routes: safetyRoutes(),
          ),
        ),
      );

  testWidgets('opens with the Arabic title', (WidgetTester tester) async {
    useTallScreen(tester);
    await tester.pumpWidget(routerApp());
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>(SafetySettingsScreen.screenKey)), findsOneWidget);
    expect(find.text('الأمان والخصوصية'), findsOneWidget);
  });

  test('the stream provider starts in the loading state', () {
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[safetyRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(container.dispose);

    expect(container.read(safetySettingsProvider).isLoading, isTrue);
  });

  testWidgets('an error shows the message and a retry button', (WidgetTester tester) async {
    useTallScreen(tester);
    repository.failLoad = true;
    await tester.pumpWidget(routerApp());
    await tester.pumpAndSettle();

    expect(find.textContaining('تعذّر تحميل إعدادات الأمان'), findsOneWidget);
    expect(find.text('إعادة المحاولة'), findsOneWidget);

    repository.failLoad = false;
    await tester.tap(find.text('إعادة المحاولة'));
    await tester.pumpAndSettle();
    expect(find.text('الأمان والخصوصية'), findsOneWidget);
    expect(find.textContaining('تعذّر تحميل'), findsNothing);
  });

  testWidgets('renders the three sections in order', (WidgetTester tester) async {
    useTallScreen(tester);
    await tester.pumpWidget(routerApp());
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('safety-section-personal')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('safety-section-sharing')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('safety-section-emergency')), findsOneWidget);
    expect(find.text('الحماية الشخصية'), findsOneWidget);
    expect(find.text('المشاركة والأمان'), findsOneWidget);
    expect(find.text('الطوارئ'), findsOneWidget);
  });

  testWidgets('renders exactly eleven toggles, each with a stable key',
      (WidgetTester tester) async {
    useTallScreen(tester);
    await tester.pumpWidget(routerApp());
    await tester.pumpAndSettle();

    expect(find.byType(Switch), findsNWidgets(11));
    expect(find.byKey(const ValueKey<String>('safety-toggle-share_live_location')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('safety-toggle-require_ride_pin')), findsOneWidget);
    // The twelfth column is automatic, never a switch.
    expect(find.byKey(const ValueKey<String>('safety-toggle-sos_on_route_deviation')), findsNothing);
  });

  testWidgets('the automatic rule is not offered as a toggle', (WidgetTester tester) async {
    useTallScreen(tester);
    await tester.pumpWidget(routerApp());
    await tester.pumpAndSettle();

    expect(
      SafetyToggle.values.where((SafetyToggle t) => t.section == SafetySection.automatic).length,
      1,
    );
    expect(find.text('تنبيه عند الانحراف'), findsNothing);
  });

  testWidgets('a toggle saves itself after the debounce', (WidgetTester tester) async {
    useTallScreen(tester);
    await tester.pumpWidget(routerApp());
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('safety-toggle-record_audio')));
    await tester.pump(const Duration(milliseconds: 700));

    expect(repository.saved, isNotEmpty);
    expect(repository.saved.last.isOn(SafetyToggle.recordAudio), isTrue);
  });

  testWidgets('the sticky button flushes and confirms', (WidgetTester tester) async {
    useTallScreen(tester);
    await tester.pumpWidget(routerApp());
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('safety-save-button')));
    await tester.pumpAndSettle();

    expect(repository.saved.length, 1);
    expect(find.text('تم حفظ الإعدادات'), findsOneWidget);
  });

  testWidgets('a failed save rolls back and shows the error snackbar',
      (WidgetTester tester) async {
    useTallScreen(tester);
    repository.failSave = true;
    await tester.pumpWidget(routerApp());
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('safety-toggle-record_audio')));
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump();

    expect(find.textContaining('لم يتم حفظ'), findsOneWidget);
    final Switch audio = tester.widget<Switch>(
      find.byKey(const ValueKey<String>('safety-toggle-record_audio')),
    );
    expect(audio.value, isFalse);
  });

  testWidgets('the trusted contacts are listed', (WidgetTester tester) async {
    useTallScreen(tester);
    await tester.pumpWidget(routerApp());
    await tester.pumpAndSettle();

    expect(find.textContaining('جهات الاتصال الموثوقة (3/3)'), findsOneWidget);
    expect(find.textContaining('منى أحمد'), findsOneWidget);
    expect(find.textContaining('خالد محمود'), findsOneWidget);
    expect(find.textContaining('سارة محمد'), findsOneWidget);
  });

  testWidgets('the contacts link opens the emergency screen', (WidgetTester tester) async {
    useTallScreen(tester);
    await tester.pumpWidget(routerApp());
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('safety-edit-contacts')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>(EmergencyContactsScreen.screenKey)),
      findsOneWidget,
    );
    expect(find.text('جهات اتصال الطوارئ'), findsOneWidget);
  });
}
