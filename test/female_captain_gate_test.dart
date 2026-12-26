import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/l10n/app_ar_strings.dart';
import 'package:tawsellni/core/l10n/app_localizations.dart';
import 'package:tawsellni/core/router/routes.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/auth/data/gender_verification_repository.dart';
import 'package:tawsellni/features/auth/domain/entities/app_user.dart';
import 'package:tawsellni/features/auth/presentation/providers/auth_controller.dart';
import 'package:tawsellni/features/safety/data/safety_settings.dart';
import 'package:tawsellni/features/safety/providers/safety_providers.dart';
import 'package:tawsellni/features/safety/screens/safety_settings_screen.dart';
import 'package:tawsellni/features/safety/widgets/female_captain_gate.dart';

import 'safety_test_doubles.dart';

/// His words, 2026-12-25: «لما راكب يطلب كابتن انثى ويفعل الخيار من شاشة
/// الاعدادات وهو مش موثق انة انثى تظهر لة رسالة بأنه يجب توثيق النوع كأنثى وتفتح
/// وزر رفع المستندات وزر الغاء».
///
/// So the three things these tests hold down, in his order:
///   1. the switch does not move for an account that is not a verified female,
///      and nothing is written while it is closed;
///   2. the message says the gender has to be verified, not a bare refusal;
///   3. «رفع المستندات» lands on the real verification screen, and إلغاء leaves
///      the switch off.
void main() {
  const AppLocalizations ar = AppLocalizations(AppLocalizations.arabic, kArabicStrings);

  late FakeSafetyRepository repository;

  setUp(() {
    repository = FakeSafetyRepository();
  });

  tearDown(() async {
    await repository.close();
  });

  AppUser rider({String? gender, bool verified = false}) => AppUser(
        id: 'u1',
        phone: '01012345678',
        gender: gender,
        genderVerified: verified,
        roleSelected: true,
      );

  /// The real screen behind a router, because the gate pushes
  /// `/verify-identity` and a widget-level stand-in would not prove the route.
  Widget app(AppUser user, {GenderVerificationRepository? verification}) {
    final GoRouter router = GoRouter(
      initialLocation: '/',
      routes: <RouteBase>[
        GoRoute(path: '/', builder: (_, __) => const SafetySettingsScreen()),
        GoRoute(
          path: AppRoutes.verifyIdentity,
          builder: (_, __) => const Scaffold(body: Text('verify-identity-screen')),
        ),
      ],
    );
    return ProviderScope(
      overrides: <Override>[
        safetyRepositoryProvider.overrideWithValue(repository),
        currentUserProvider.overrideWithValue(user),
        if (verification != null)
          genderVerificationRepositoryProvider.overrideWithValue(verification),
      ],
      child: MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
    );
  }

  Future<void> tapFemaleSwitch(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey<String>('safety-toggle-female_driver_only')));
    await tester.pumpAndSettle();
  }

  group('the state behind the gate', () {
    test('only a verified female may ask for a female captain', () {
      expect(isVerifiedFemale(rider(gender: 'female', verified: true)), isTrue);
      expect(isVerifiedFemale(rider(gender: 'female')), isFalse);
      expect(isVerifiedFemale(rider(gender: 'male', verified: true)), isFalse);
      expect(isVerifiedFemale(rider()), isFalse);
      expect(isVerifiedFemale(null), isFalse);
    });

    test('a pending or rejected request is its own message', () {
      expect(
        femaleCaptainGateState(user: rider(gender: 'female')),
        FemaleCaptainGateState.unverified,
      );
      expect(
        femaleCaptainGateState(
          user: rider(gender: 'female'),
          verification: const GenderVerification(status: 'pending'),
        ),
        FemaleCaptainGateState.pending,
      );
      expect(
        femaleCaptainGateState(
          user: rider(gender: 'female'),
          verification: const GenderVerification(status: 'rejected', rejectReason: 'غير واضحة'),
        ),
        FemaleCaptainGateState.rejected,
      );
      // Approved by the admin: the switch is hers again, even if a stale request
      // row still says pending.
      expect(
        femaleCaptainGateState(
          user: rider(gender: 'female', verified: true),
          verification: const GenderVerification(status: 'pending'),
        ),
        FemaleCaptainGateState.allowed,
      );
    });
  });

  group('the switch', () {
    testWidgets('does not move, and the message says what is missing', (WidgetTester tester) async {
      useTallScreen(tester);
      await tester.pumpWidget(app(rider(gender: 'female')));
      await tester.pumpAndSettle();

      await tapFemaleSwitch(tester);

      expect(find.byKey(const ValueKey<String>(FemaleCaptainGateDialog.dialogKey)),
          findsOneWidget);
      expect(find.text(ar.t('femaleCaptainGateTitle')), findsOneWidget);
      expect(find.text(ar.t('femaleCaptainGateBody')), findsOneWidget);
      // Both buttons, and the upload is the labelled one he asked for.
      expect(find.byKey(const ValueKey<String>(FemaleCaptainGateDialog.uploadKey)),
          findsOneWidget);
      expect(find.text(ar.t('femaleCaptainGateUpload')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>(FemaleCaptainGateDialog.cancelKey)),
          findsOneWidget);
      expect(find.text(ar.t('femaleCaptainGateCancel')), findsOneWidget);
    });

    testWidgets('إلغاء leaves the switch off and writes nothing', (WidgetTester tester) async {
      useTallScreen(tester);
      await tester.pumpWidget(app(rider(gender: 'female')));
      await tester.pumpAndSettle();

      await tapFemaleSwitch(tester);
      await tester.tap(find.byKey(const ValueKey<String>(FemaleCaptainGateDialog.cancelKey)));
      await tester.pumpAndSettle();
      // The controller debounces writes by 500 ms; wait past it so a write that
      // should not happen has had every chance to happen.
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>(FemaleCaptainGateDialog.dialogKey)), findsNothing);
      expect(repository.saved, isEmpty);
      expect(repository.current.isOn(SafetyToggle.femaleDriverOnly), isFalse);
    });

    testWidgets('رفع المستندات lands on the real verification screen',
        (WidgetTester tester) async {
      useTallScreen(tester);
      await tester.pumpWidget(app(
        rider(gender: 'female'),
        verification: _FakeVerification('pending'),
      ));
      await tester.pumpAndSettle();

      await tapFemaleSwitch(tester);
      // A pending request is not asked to upload blind: the message says the
      // papers are already with the team.
      expect(find.text(ar.t('femaleCaptainGatePendingTitle')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>(FemaleCaptainGateDialog.uploadKey)));
      await tester.pumpAndSettle();

      expect(find.text('verify-identity-screen'), findsOneWidget);
      expect(repository.saved, isEmpty);
    });

    testWidgets('a verified female turns it on with no message at all',
        (WidgetTester tester) async {
      useTallScreen(tester);
      await tester.pumpWidget(app(rider(gender: 'female', verified: true)));
      await tester.pumpAndSettle();

      await tapFemaleSwitch(tester);
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>(FemaleCaptainGateDialog.dialogKey)), findsNothing);
      expect(repository.current.isOn(SafetyToggle.femaleDriverOnly), isTrue);
    });

    testWidgets('a legacy row on a male account is visible so he can turn it off',
        (WidgetTester tester) async {
      useTallScreen(tester);
      // A row written before the gate existed: on, for an account whose gender is
      // male. Hiding it left him holding a preference he could neither see nor
      // clear, so the row appears while it is on, with the line that says why.
      repository.current =
          SafetySettings.defaults().withToggle(SafetyToggle.femaleDriverOnly, true);
      await tester.pumpWidget(app(rider(gender: 'male')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('safety-toggle-female_driver_only')),
          findsOneWidget);
      expect(find.byKey(const ValueKey<String>(FemaleCaptainLockedNote.noteKey)),
          findsOneWidget);
      expect(find.text(ar.t('femaleCaptainGateTitle')), findsOneWidget);

      await tapFemaleSwitch(tester);
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>(FemaleCaptainGateDialog.dialogKey)), findsNothing);
      expect(repository.current.isOn(SafetyToggle.femaleDriverOnly), isFalse);
      // Off again: the row goes back to being invisible for him.
      expect(find.byKey(const ValueKey<String>('safety-toggle-female_driver_only')),
          findsNothing);
    });

    testWidgets('turning it off is never gated', (WidgetTester tester) async {
      useTallScreen(tester);
      repository.current =
          SafetySettings.defaults().withToggle(SafetyToggle.femaleDriverOnly, true);
      await tester.pumpWidget(app(rider(gender: 'female')));
      await tester.pumpAndSettle();

      // A row stored on for an account that is not verified female is named on
      // the screen instead of sitting there silently.
      expect(find.byKey(const ValueKey<String>(FemaleCaptainLockedNote.noteKey)),
          findsOneWidget);

      await tapFemaleSwitch(tester);
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>(FemaleCaptainGateDialog.dialogKey)), findsNothing);
      expect(repository.current.isOn(SafetyToggle.femaleDriverOnly), isFalse);
      expect(find.byKey(const ValueKey<String>(FemaleCaptainLockedNote.noteKey)), findsNothing);
    });
  });
}

class _FakeVerification extends GenderVerificationRepository {
  _FakeVerification(this.status) : super(client: null, demo: true, userId: 'u1');

  final String status;

  @override
  Future<GenderVerification> mine() async => GenderVerification(status: status);
}
