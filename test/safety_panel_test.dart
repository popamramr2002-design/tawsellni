import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:tawsellni/core/config/feature_flags.dart';
import 'package:tawsellni/core/router/routes.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/_placeholders/placeholder_screen.dart';
import 'package:tawsellni/features/safety/data/safety_settings.dart';
import 'package:tawsellni/features/safety/providers/safety_providers.dart';
import 'package:tawsellni/features/safety/safety_routes.dart';
import 'package:tawsellni/features/safety/screens/emergency_contacts_screen.dart';
import 'package:tawsellni/features/safety/screens/ride_safety_entry_screen.dart';
import 'package:tawsellni/features/safety/widgets/safety_settings_panel.dart';

import 'safety_test_doubles.dart';

/// Phase A — Step 4: the shared panel, collapsed → expanded → toggle → save, and
/// the `safety_panel_enabled` gate on `/ride`.
void main() {
  late FakeSafetyRepository repository;

  setUp(() {
    repository = FakeSafetyRepository(initial: settingsWithContacts());
    FeatureFlags.setSafetyPanelEnabled(false);
  });

  tearDown(() async {
    await repository.close();
    FeatureFlags.setSafetyPanelEnabled(false);
  });

  Widget panelApp() => ProviderScope(
        overrides: <Override>[safetyRepositoryProvider.overrideWithValue(repository)],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(body: SingleChildScrollView(child: SafetySettingsPanel())),
        ),
      );

  testWidgets('collapsed it reports how many switches are on', (WidgetTester tester) async {
    useTallScreen(tester);
    await tester.pumpWidget(panelApp());
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('safety-panel')), findsOneWidget);
    expect(find.text('6 إعدادات أمان مفعّلة'), findsOneWidget);
    expect(find.byType(Switch), findsNothing);
  });

  testWidgets('expanding reveals the eleven switches', (WidgetTester tester) async {
    useTallScreen(tester);
    await tester.pumpWidget(panelApp());
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('safety-panel-toggle')));
    await tester.pumpAndSettle();

    expect(find.byType(Switch), findsNWidgets(11));
    expect(find.byKey(const ValueKey<String>('safety-panel-edit-contacts')), findsOneWidget);
  });

  testWidgets('a panel toggle saves itself', (WidgetTester tester) async {
    useTallScreen(tester);
    await tester.pumpWidget(panelApp());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('safety-panel-toggle')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('safety-toggle-panel-record_audio')));
    await tester.pump(const Duration(milliseconds: 700));

    expect(repository.saved.last.isOn(SafetyToggle.recordAudio), isTrue);
  });

  testWidgets('the panel summary counts only the visible switches',
      (WidgetTester tester) async {
    useTallScreen(tester);
    repository = FakeSafetyRepository();
    await tester.pumpWidget(panelApp());
    await tester.pumpAndSettle();

    // Seven columns are true, but only six of them are user-facing.
    expect(find.text('6 إعدادات أمان مفعّلة'), findsOneWidget);
  });

  testWidgets('the contacts shortcut opens the emergency screen',
      (WidgetTester tester) async {
    useTallScreen(tester);
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[safetyRepositoryProvider.overrideWithValue(repository)],
        child: MaterialApp.router(
          theme: AppTheme.light(),
          routerConfig: GoRouter(
            initialLocation: '/settings/safety',
            routes: <RouteBase>[
              GoRoute(
                path: '/settings/safety',
                builder: (_, __) => const Scaffold(
                  body: SingleChildScrollView(child: SafetySettingsPanel(initiallyExpanded: true)),
                ),
              ),
              ...safetyRoutes(),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('safety-panel-edit-contacts')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>(EmergencyContactsScreen.screenKey)),
      findsOneWidget,
    );
  });

  group('/ride', () {
    Widget rideApp() => ProviderScope(
          overrides: <Override>[safetyRepositoryProvider.overrideWithValue(repository)],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const RideSafetyEntryScreen(referenceId: 'trip-7'),
          ),
        );

    testWidgets('with the flag off it is still the Step 2 placeholder',
        (WidgetTester tester) async {
    useTallScreen(tester);
      FeatureFlags.setSafetyPanelEnabled(false);
      await tester.pumpWidget(rideApp());
      await tester.pumpAndSettle();

      expect(find.byType(PlaceholderScreen), findsOneWidget);
      expect(find.byType(SafetySettingsPanel), findsNothing);
      expect(find.text('اطلب مشوار'), findsWidgets);
    });

    testWidgets('with the flag on the panel sits at the top', (WidgetTester tester) async {
    useTallScreen(tester);
      FeatureFlags.setSafetyPanelEnabled(true);
      await tester.pumpWidget(rideApp());
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>(RideSafetyEntryScreen.screenKey)), findsOneWidget);
      expect(find.byType(SafetySettingsPanel), findsOneWidget);
      expect(find.byType(PlaceholderScreen), findsNothing);
      expect(find.text('شاشة الحجز تُبنى في Step 6'), findsOneWidget);
      expect(find.text('المعرّف: trip-7'), findsOneWidget);
    });
  });

  testWidgets('the panel carries a Semantics label', (WidgetTester tester) async {
    useTallScreen(tester);
    await tester.pumpWidget(panelApp());
    await tester.pumpAndSettle();

    expect(find.bySemanticsLabel('لوحة الأمان'), findsOneWidget);
  });

  testWidgets('the contacts shortcut is inside the AppRoutes constant',
      (WidgetTester tester) async {
    useTallScreen(tester);
    expect(AppRoutes.emergencySettings, '/settings/emergency');
    expect(AppRoutes.safetySettings, '/settings/safety');
  });
}
