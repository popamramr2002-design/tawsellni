import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/auth/domain/entities/app_user.dart';
import 'package:tawsellni/features/auth/presentation/providers/auth_controller.dart';
import 'package:tawsellni/features/rides/domain/entities/ride_models.dart';
import 'package:tawsellni/features/safety/data/safety_settings.dart';
import 'package:tawsellni/features/safety/providers/safety_providers.dart';
import 'package:tawsellni/features/safety/widgets/female_captain_banner.dart';

import 'safety_test_doubles.dart';

/// G4 / DEBT-033 — the rider's «سائقات فقط» switch used to be one-way: turning
/// it on hid nothing and said nothing, so a rider could sit in `searching` with
/// no captain able to accept (0043 rejects the male captain at accept time).
///
/// These three states are the whole feature on the rider side: a number when
/// someone can come, an honest warning plus a way out when nobody can, and
/// silence when the preference is off (a banner there would be noise, and the
/// count is a live query that costs a round trip).
void main() {
  late FakeSafetyRepository repository;

  setUp(() {
    repository = FakeSafetyRepository();
  });

  tearDown(() async {
    await repository.close();
  });

  const RidePlace pickup = RidePlace(label: 'المعادي', lat: 30.0444, lng: 31.2357);

  AppUser femaleRider() => const AppUser(
        id: 'u1',
        phone: '01012345678',
        gender: 'female',
        roleSelected: true,
      );

  /// The booking screen's real wiring: the switch the banner sees is the one the
  /// safety controller persists, not a hard-coded `true`.
  Widget wired() => ProviderScope(
        overrides: <Override>[
          safetyRepositoryProvider.overrideWithValue(repository),
          currentUserProvider.overrideWithValue(femaleRider()),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Consumer(
              builder: (BuildContext context, WidgetRef ref, Widget? _) => FemaleCaptainBanner(
                from: pickup,
                enabled: ref.watch(safetyControllerProvider).isOn(SafetyToggle.femaleDriverOnly),
              ),
            ),
          ),
        ),
      );

  Widget app({required bool enabled, RidePlace? from = pickup}) => ProviderScope(
        overrides: <Override>[
          safetyRepositoryProvider.overrideWithValue(repository),
          currentUserProvider.overrideWithValue(femaleRider()),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: FemaleCaptainBanner(from: from ?? pickup, enabled: enabled),
          ),
        ),
      );

  testWidgets('says how many female captains are available', (WidgetTester tester) async {
    repository.captains = 2;
    await tester.pumpWidget(app(enabled: true));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>(FemaleCaptainBanner.bannerKey)), findsOneWidget);
    expect(find.text('2 سائقات متاحات الآن'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>(FemaleCaptainBanner.emptyKey)), findsNothing);
  });

  testWidgets('one captain is worded in the singular', (WidgetTester tester) async {
    repository.captains = 1;
    await tester.pumpWidget(app(enabled: true));
    await tester.pumpAndSettle();

    expect(find.text('سائقة واحدة متاحة الآن'), findsOneWidget);
  });

  testWidgets('zero captains warns, and cancelling the preference turns it off',
      (WidgetTester tester) async {
    repository.captains = 0;
    // The switch starts on, exactly like a stored preference.
    repository.current = SafetySettings.defaults()
        .withToggle(SafetyToggle.femaleDriverOnly, true);
    await tester.pumpWidget(wired());
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>(FemaleCaptainBanner.emptyKey)), findsOneWidget);
    expect(find.text('لا سائقات متاحات — قد يطول الانتظار'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>(FemaleCaptainBanner.cancelKey)));
    // The controller debounces writes (500 ms), so the frame pump alone would
    // assert before the repository ever sees the toggle.
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();

    // The preference is written through the same controller as the Safety
    // screen, so the toggle-off is persisted, not a local UI flag.
    expect(repository.saved, isNotEmpty);
    expect(repository.current.isOn(SafetyToggle.femaleDriverOnly), isFalse);
  });

  testWidgets('stays out of the way when the preference is off', (WidgetTester tester) async {
    repository.captains = 0;
    await tester.pumpWidget(app(enabled: false));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>(FemaleCaptainBanner.bannerKey)), findsNothing);
    expect(find.byKey(const ValueKey<String>(FemaleCaptainBanner.emptyKey)), findsNothing);
  });

  testWidgets('a failed count renders nothing instead of a false warning',
      (WidgetTester tester) async {
    repository.failCount = true;
    await tester.pumpWidget(app(enabled: true));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>(FemaleCaptainBanner.emptyKey)), findsNothing);
    expect(find.byKey(const ValueKey<String>(FemaleCaptainBanner.bannerKey)), findsNothing);
  });

  testWidgets('the banner is a live region so screen readers announce the count',
      (WidgetTester tester) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    repository.captains = 3;
    await tester.pumpWidget(app(enabled: true));
    await tester.pumpAndSettle();

    expect(
      tester.getSemantics(find.byKey(const ValueKey<String>(FemaleCaptainBanner.bannerKey))),
      isSemantics(label: '3 سائقة متاحة الآن', isLiveRegion: true),
    );
    handle.dispose();
  });
}
