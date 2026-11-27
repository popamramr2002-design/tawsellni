import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/features/school/presentation/student_tracking_screen.dart';

import 'support/school_harness.dart';

Future<void> pumpTracking(
  WidgetTester tester,
  ProviderContainer container, {
  String studentId = youssefId,
}) async {
  useTallScreen(tester, height: 1800);
  await tester.pumpWidget(
    schoolRouterApp(StudentTrackingScreen(studentId: studentId), container),
  );
  await tester.pump();
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('shows the child, the phase of the day and the line contacts',
      (WidgetTester tester) async {
    final ProviderContainer container = schoolContainer();
    await pumpTracking(tester, container);

    expect(
      find.byKey(const ValueKey<String>(StudentTrackingScreen.screenKey)),
      findsOneWidget,
    );
    expect(find.text('يوسف أحمد'), findsOneWidget);
    expect(find.text('في الحافلة'), findsOneWidget);
    expect(find.text('المشرفة'), findsOneWidget);
    expect(find.text(demoLine(youssefLineId).matronName!), findsOneWidget);
    // The seeded line departs 06:45 and returns 14:30.
    expect(find.text('06:45'), findsOneWidget);
    expect(find.text('14:30'), findsOneWidget);
  });

  testWidgets('the progress card reflects the attendance mark',
      (WidgetTester tester) async {
    final ProviderContainer container = schoolContainer();
    await pumpTracking(tester, container);

    final LinearProgressIndicator progress = tester.widget<LinearProgressIndicator>(
      find.byKey(const ValueKey<String>('tracking-progress')),
    );
    expect(progress.value, closeTo(0.45, 0.001));
    expect(find.byKey(const ValueKey<String>('tracking-attendance')), findsOneWidget);
  });

  testWidgets('explains that the phase is derived, not a live position',
      (WidgetTester tester) async {
    final ProviderContainer container = schoolContainer();
    await pumpTracking(tester, container);

    expect(find.byKey(const ValueKey<String>('tracking-note')), findsOneWidget);
    expect(find.textContaining('وليست موقعًا حيًا'), findsOneWidget);
  });

  testWidgets('the absence button opens the absence screen',
      (WidgetTester tester) async {
    final ProviderContainer container = schoolContainer();
    await pumpTracking(tester, container);

    await tester.ensureVisible(
      find.byKey(const ValueKey<String>('tracking-absence')),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('tracking-absence')));
    await tester.pumpAndSettle();

    expect(find.text('absence-marker-$youssefId'), findsOneWidget);
  });

  testWidgets('a child whose line has no matron cannot be called',
      (WidgetTester tester) async {
    final ProviderContainer container = schoolContainer();
    await pumpTracking(tester, container, studentId: malakId);

    final OutlinedButton button =
        tester.widget<OutlinedButton>(find.byKey(const ValueKey<String>('tracking-call')));
    expect(button.onPressed, isNull);
    expect(find.text('ملك محمد'), findsOneWidget);
  });

  testWidgets('an unknown child shows an empty state', (WidgetTester tester) async {
    final ProviderContainer container = schoolContainer();
    await pumpTracking(tester, container, studentId: 'not-a-student');

    expect(find.text('الطالب غير موجود'), findsOneWidget);
  });

  testWidgets('a failing read offers a retry', (WidgetTester tester) async {
    final ProviderContainer container = schoolContainer(
      repository: FailingSchoolRepository(failTrips: true),
    );
    await pumpTracking(tester, container);

    expect(find.text('تعذّر تحميل حالة الطالب.'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('retry-button')), findsOneWidget);
  });
}
