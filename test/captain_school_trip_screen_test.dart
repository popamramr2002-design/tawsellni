import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/demo/demo_store.dart';
import 'package:tawsellni/features/school/data/school_repository.dart';
import 'package:tawsellni/features/school/domain/entities/student_models.dart';
import 'package:tawsellni/features/school/presentation/captain_school_trip_screen.dart';

import 'support/school_harness.dart';

class EmptyRunRepository extends SchoolRepository {
  EmptyRunRepository() : super(client: null, demo: true, userId: DemoStore.captainId);

  @override
  Future<SchoolRun> captainRun(String lineId) async =>
      SchoolRun(line: demoLine(lineId), students: const <Student>[]);
}

Future<void> pumpRun(
  WidgetTester tester,
  ProviderContainer container, {
  String lineId = youssefLineId,
}) async {
  useTallScreen(tester, height: 1800);
  await tester.pumpWidget(
    schoolRouterApp(CaptainSchoolTripScreen(lineId: lineId), container),
  );
  await tester.pump();
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('lists today\'s children and where the run stands',
      (WidgetTester tester) async {
    final ProviderContainer container = schoolContainer(
      captainRepository: demoCaptainRepository(),
    );
    await pumpRun(tester, container);

    expect(
      find.byKey(const ValueKey<String>(CaptainSchoolTripScreen.screenKey)),
      findsOneWidget,
    );
    expect(find.text('مدرسة النيل الدولية'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('run-student-$youssefId')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('run-student-$saraId')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey<String>('run-count'))).data,
      '١ من ٢',
    );
  });

  testWidgets('finishing waits until every child is handled',
      (WidgetTester tester) async {
    final ProviderContainer container = schoolContainer(
      captainRepository: demoCaptainRepository(),
    );
    await pumpRun(tester, container);

    FilledButton finish =
        tester.widget<FilledButton>(find.byKey(const ValueKey<String>('run-finish')));
    expect(finish.onPressed, isNull);

    await tester.ensureVisible(find.byKey(const ValueKey<String>('run-pickup-$saraId')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('run-pickup-$saraId')));
    await tester.pumpAndSettle();

    expect(
      tester.widget<Text>(find.byKey(const ValueKey<String>('run-count'))).data,
      '٢ من ٢',
    );
    finish =
        tester.widget<FilledButton>(find.byKey(const ValueKey<String>('run-finish')));
    expect(finish.onPressed, isNotNull);
    expect(find.text('إنهاء الرحلة'), findsOneWidget);
  });

  testWidgets('a mark goes through the repository and sticks',
      (WidgetTester tester) async {
    final RecordingCaptainRepository captain = RecordingCaptainRepository();
    final ProviderContainer container = schoolContainer(captainRepository: captain);
    await pumpRun(tester, container);

    await tester.ensureVisible(find.byKey(const ValueKey<String>('run-absent-$saraId')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('run-absent-$saraId')));
    await tester.pumpAndSettle();

    expect(captain.marks.single.studentId, saraId);
    expect(captain.marks.single.status, SchoolAttendanceStatus.absent);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey<String>('run-count'))).data,
      '٢ من ٢',
    );
  });

  testWidgets('finishing asks first, then leaves the screen',
      (WidgetTester tester) async {
    final ProviderContainer container = schoolContainer(
      captainRepository: demoCaptainRepository(),
    );
    await pumpRun(tester, container);

    await tester.ensureVisible(find.byKey(const ValueKey<String>('run-pickup-$saraId')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('run-pickup-$saraId')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('run-finish')));
    await tester.pumpAndSettle();

    expect(find.text('إنهاء الرحلة؟'), findsOneWidget);
    await tester.tap(find.text('إنهاء'));
    await tester.pumpAndSettle();

    expect(find.text('captain-school-marker'), findsOneWidget);
  });

  testWidgets('a line with no children says so', (WidgetTester tester) async {
    final ProviderContainer container =
        schoolContainer(captainRepository: EmptyRunRepository());
    await pumpRun(tester, container);

    expect(find.text('لا طلاب على هذا الخط'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('run-finish')), findsNothing);
  });

  testWidgets('a failing read shows the error state', (WidgetTester tester) async {
    final ProviderContainer container = schoolContainer(
      captainRepository: FailingSchoolRepository(failRun: true, captain: true),
    );
    await pumpRun(tester, container);

    expect(find.text('تعذّر تحميل رحلة المدرسة.'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('retry-button')), findsOneWidget);
  });
}
