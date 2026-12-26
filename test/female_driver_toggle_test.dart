import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/auth/domain/entities/app_user.dart';
import 'package:tawsellni/features/auth/presentation/providers/auth_controller.dart';
import 'package:tawsellni/features/safety/data/safety_settings.dart';
import 'package:tawsellni/features/safety/providers/safety_providers.dart';
import 'package:tawsellni/features/safety/screens/safety_settings_screen.dart';
import 'package:tawsellni/features/safety/widgets/female_captain_gate.dart';
import 'package:tawsellni/features/safety/widgets/safety_settings_panel.dart';

import 'package:material_ui/material_ui.dart';

import 'safety_test_doubles.dart';

/// Phase A — Step 5: closes DEBT-005 — the female-driver preference exists, is
/// stored, and is offered to women (or to an account with no gender yet).
void main() {
  late FakeSafetyRepository repository;

  setUp(() {
    repository = FakeSafetyRepository();
  });

  tearDown(() async {
    await repository.close();
  });

  AppUser user(String? gender, {bool verified = true}) => AppUser(
        id: 'u1',
        phone: '01012345678',
        gender: gender,
        genderVerified: verified && gender == 'female',
        roleSelected: true,
      );

  Widget app(String? gender, {Widget? child, bool verified = true}) => ProviderScope(
        overrides: <Override>[
          safetyRepositoryProvider.overrideWithValue(repository),
          currentUserProvider.overrideWithValue(user(gender, verified: verified)),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: child ?? const SafetySettingsScreen(),
        ),
      );

  group('model', () {
    test('female_driver_only is one of the twelve columns', () {
      expect(SafetyToggle.values.length, 12);
      expect(SafetyToggle.femaleDriverOnly.dbColumn, 'female_driver_only');
      expect(SafetyToggle.values.where((SafetyToggle t) => t.dbColumn == 'female_driver_only').length, 1);
    });

    test('it defaults to off, like the SQL default', () {
      expect(SafetySettings.defaults().isOn(SafetyToggle.femaleDriverOnly), isFalse);
      expect(defaultSafetyValue(SafetyToggle.femaleDriverOnly), isFalse);
    });

    test('visibleFor: eleven for women and for unknown, ten for men', () {
      expect(SafetyToggle.visibleFor('female').length, 11);
      expect(SafetyToggle.visibleFor(null).length, 11);
      expect(SafetyToggle.visibleFor('male').length, 10);
      expect(SafetyToggle.visibleFor('male').contains(SafetyToggle.femaleDriverOnly), isFalse);
      expect(SafetyToggle.visibleFor('female').contains(SafetyToggle.femaleDriverOnly), isTrue);
    });

    test('the unknown-gender hint is only for unknown', () {
      expect(SafetyToggle.needsFemaleOnlyNote(null), isTrue);
      expect(SafetyToggle.needsFemaleOnlyNote('female'), isFalse);
      expect(SafetyToggle.needsFemaleOnlyNote('male'), isFalse);
    });

    test('the gender-aware count ignores the hidden switch', () {
      final SafetySettings on = SafetySettings.defaults()
          .withToggle(SafetyToggle.femaleDriverOnly, true);
      expect(on.visibleEnabledCountFor('female'), 7);
      expect(on.visibleEnabledCountFor('male'), 6);
      expect(on.visibleEnabledCount, 7);
    });

    test('the column round-trips through JSON', () {
      final SafetySettings on =
          SafetySettings.defaults().withToggle(SafetyToggle.femaleDriverOnly, true);
      expect(on.toJson()['female_driver_only'], isTrue);
      expect(SafetySettings.fromJson(on.toJson()).isOn(SafetyToggle.femaleDriverOnly), isTrue);
    });
  });

  group('screen', () {
    testWidgets('a woman sees eleven switches and no hint',
        (WidgetTester tester) async {
      useTallScreen(tester);
      await tester.pumpWidget(app('female'));
      await tester.pumpAndSettle();

      expect(find.byType(Switch), findsNWidgets(11));
      expect(find.byKey(const ValueKey<String>('safety-toggle-female_driver_only')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('safety-female-only-note')), findsNothing);
    });

    testWidgets('a man does not see the switch', (WidgetTester tester) async {
      useTallScreen(tester);
      await tester.pumpWidget(app('male'));
      await tester.pumpAndSettle();

      expect(find.byType(Switch), findsNWidgets(10));
      expect(find.byKey(const ValueKey<String>('safety-toggle-female_driver_only')), findsNothing);
      expect(find.byKey(const ValueKey<String>('safety-female-only-note')), findsNothing);
    });

    testWidgets('an account without gender sees it with the note',
        (WidgetTester tester) async {
      useTallScreen(tester);
      await tester.pumpWidget(app(null));
      await tester.pumpAndSettle();

      expect(find.byType(Switch), findsNWidgets(11));
      expect(find.byKey(const ValueKey<String>('safety-toggle-female_driver_only')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('safety-female-only-note')), findsOneWidget);
      expect(find.textContaining('متاح فقط للنساء'), findsOneWidget);
    });

    testWidgets('toggling it saves the column', (WidgetTester tester) async {
      useTallScreen(tester);
      await tester.pumpWidget(app('female'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey<String>('safety-toggle-female_driver_only')));
      await tester.pump(const Duration(milliseconds: 700));

      expect(repository.saved, isNotEmpty);
      expect(repository.saved.last.isOn(SafetyToggle.femaleDriverOnly), isTrue);
    });

    testWidgets('an unverified woman cannot turn on the female-only switch',
        (WidgetTester tester) async {
      useTallScreen(tester);
      await tester.pumpWidget(app('female', verified: false));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey<String>('safety-toggle-female_driver_only')));
      await tester.pumpAndSettle();

      expect(repository.saved, isEmpty);
      // The refusal is the gate's message now, not a snackbar that says nothing
      // about how to fix it (his words, 2026-12-25).
      expect(find.byKey(const ValueKey<String>(FemaleCaptainGateDialog.dialogKey)),
          findsOneWidget);
      expect(find.byKey(const ValueKey<String>(FemaleCaptainGateDialog.uploadKey)),
          findsOneWidget);
      expect(find.byKey(const ValueKey<String>(FemaleCaptainGateDialog.cancelKey)),
          findsOneWidget);
    });
  });

  group('panel', () {
    testWidgets('a man sees ten, a woman eleven', (WidgetTester tester) async {
      useTallScreen(tester);
      await tester.pumpWidget(
        app('female', child: const Scaffold(body: SafetySettingsPanel(initiallyExpanded: true))),
      );
      await tester.pumpAndSettle();
      expect(find.byType(Switch), findsNWidgets(11));

      await tester.pumpWidget(
        app('male', child: const Scaffold(body: SafetySettingsPanel(initiallyExpanded: true))),
      );
      await tester.pumpAndSettle();
      expect(find.byType(Switch), findsNWidgets(10));
    });
  });
}
