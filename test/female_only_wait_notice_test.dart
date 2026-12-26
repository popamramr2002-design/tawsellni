import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/rides/domain/entities/ride_models.dart';
import 'package:tawsellni/features/rides/providers/ride_providers.dart';
import 'package:tawsellni/features/rides/widgets/female_only_wait_card.dart';
import 'package:tawsellni/features/safety/data/female_only_store.dart';
import 'package:tawsellni/features/safety/data/female_only_window.dart';
import 'package:tawsellni/features/safety/data/safety_settings.dart';
import 'package:tawsellni/features/safety/providers/safety_providers.dart';

import 'safety_test_doubles.dart';

/// The card used to exist only on the tracking screen, so a rider who left that
/// screen kept a female-only request nobody could take and had no way to see it
/// or widen it. These tests hold the home-screen half: the same card, the same
/// two actions, on the screen she actually comes back to.
void main() {
  late FakeSafetyRepository repository;

  setUp(() {
    repository = FakeSafetyRepository();
  });

  tearDown(() async {
    await repository.close();
  });

  Ride ride({RideStatus status = RideStatus.confirmed, bool relaxed = false}) => const Ride(
        id: 'r1',
        from: RidePlace(label: 'المعادي', lat: 30.0444, lng: 31.2357),
      ).copyWith(status: status, femaleOnlyRelaxed: relaxed);

  Widget app({Ride? current, bool preferenceOn = true}) {
    repository.current =
        SafetySettings.defaults().withToggle(SafetyToggle.femaleDriverOnly, preferenceOn);
    return ProviderScope(
      overrides: <Override>[
        safetyRepositoryProvider.overrideWithValue(repository),
        // The stored window is the preference: 0076 keeps the boolean and the
        // window in the same row, so "off" is the window's own off state.
        femaleOnlyWindowProvider.overrideWith(
            (Ref ref) async => preferenceOn ? FemaleOnlyWindow.always : FemaleOnlyWindow.off),
        currentRideProvider.overrideWith((Ref ref) => Stream<Ride?>.value(current)),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(
          body: Directionality(
            textDirection: TextDirection.rtl,
            child: SingleChildScrollView(child: FemaleOnlyWaitNotice()),
          ),
        ),
      ),
    );
  }

  testWidgets('shows the card while her request still has no captain',
      (WidgetTester tester) async {
    repository.captains = 0;
    await tester.pumpWidget(app(current: ride()));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('female-only-wait-card')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('female-only-widen')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('female-only-wait')), findsOneWidget);
  });

  testWidgets('stays away once a captain has taken the ride', (WidgetTester tester) async {
    repository.captains = 0;
    await tester.pumpWidget(app(current: ride(status: RideStatus.accepted)));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('female-only-wait-card')), findsNothing);
  });

  testWidgets('stays away when the preference is off', (WidgetTester tester) async {
    repository.captains = 0;
    await tester.pumpWidget(app(current: ride(), preferenceOn: false));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('female-only-wait-card')), findsNothing);
  });

  testWidgets('stays away when a female captain is around', (WidgetTester tester) async {
    repository.captains = 2;
    await tester.pumpWidget(app(current: ride()));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('female-only-wait-card')), findsNothing);
  });

  testWidgets('a ride she already widened says so instead of offering it again',
      (WidgetTester tester) async {
    repository.captains = 0;
    await tester.pumpWidget(app(current: ride(relaxed: true)));
    await tester.pumpAndSettle();

    // The widening is read from the row, so a restart does not put the offer
    // back, and the screen keeps telling her what she agreed to.
    expect(find.byKey(const ValueKey<String>('female-only-widened-card')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('female-only-widen')), findsNothing);
    expect(find.byKey(const ValueKey<String>('female-only-wait-card')), findsNothing);
  });

  testWidgets('stays away when there is no live ride', (WidgetTester tester) async {
    repository.captains = 0;
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('female-only-wait-notice')), findsNothing);
  });
}
