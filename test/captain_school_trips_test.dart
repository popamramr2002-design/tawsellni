import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/features/captain/presentation/screens/captain_school_trips_screen.dart';
import 'package:tawsellni/features/school/domain/entities/school_models.dart';

import 'support/captain_drawer_harness.dart';
import 'support/captain_harness.dart';

SchoolSubscription schoolRun(String id) => SchoolSubscription(
      id: id,
      guardianId: 'g-1',
      guardianName: 'ولي أمر',
      guardianPhone: '201000000001',
      childName: 'سلمى',
      childGrade: 'الصف الثالث',
      schoolId: 's-1',
      schoolName: 'مدرسة النيل',
      schoolArea: 'المعادي',
      pickupAddress: 'شارع 9، المعادي',
      pickupLat: 30.0,
      pickupLng: 31.2,
      distanceKm: 5.5,
      vehicle: SchoolVehicle.van,
      days: const <int>[0, 1, 2, 3, 4],
      morningTime: '06:45',
      roundTrip: true,
      monthlyPrice: 1200,
      startsOn: DateTime(2026, 2, 1),
      createdAt: DateTime(2026, 1, 20),
      status: SchoolSubscriptionStatus.active,
    );

/// Part J (J2.3) — the lines assigned to this captain.
void main() {
  Future<void> pump(WidgetTester tester, ProviderContainer container) async {
    useTallCaptainScreen(tester, height: 2000);
    await tester.pumpWidget(captainDrawerApp(const CaptainSchoolTripsScreen(), container));
    await tester.pump();
    await tester.pumpAndSettle();
  }

  testWidgets('an assigned line starts its trip', (WidgetTester tester) async {
    final ProviderContainer container =
        captainDrawerContainer(schoolRuns: <SchoolSubscription>[schoolRun('line-1')]);
    await pump(tester, container);

    expect(find.byKey(const ValueKey<String>('captain-school-run-line-1')), findsOneWidget);
    expect(find.text('مدرسة النيل'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('captain-school-start-line-1')));
    await tester.pumpAndSettle();

    expect(find.text('marker-school-trip-line-1'), findsOneWidget);
  });

  testWidgets('no assigned line shows the empty state, not an empty list',
      (WidgetTester tester) async {
    final ProviderContainer container = captainDrawerContainer();
    await pump(tester, container);

    expect(find.text(testL10n.t('captain_school_empty')), findsOneWidget);
    expect(find.text(testL10n.t('captain_school_empty_hint')), findsOneWidget);
  });
}
