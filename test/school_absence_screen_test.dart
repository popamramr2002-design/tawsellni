import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/demo/demo_store.dart';
import 'package:tawsellni/features/school/domain/entities/student_models.dart';
import 'package:tawsellni/features/school/presentation/absence_report_screen.dart';

import 'support/school_harness.dart';

Future<void> pumpAbsence(
  WidgetTester tester,
  ProviderContainer container, {
  String studentId = youssefId,
}) async {
  useTallScreen(tester, height: 1800);
  await tester.pumpWidget(
    schoolRouterApp(AbsenceReportScreen(studentId: studentId), container),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('opens on today for the named child', (WidgetTester tester) async {
    final ProviderContainer container = schoolContainer();
    await pumpAbsence(tester, container);

    expect(
      find.byKey(const ValueKey<String>(AbsenceReportScreen.screenKey)),
      findsOneWidget,
    );
    expect(find.text('يوسف أحمد'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('absence-date')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('absence-submit')), findsOneWidget);
  });

  testWidgets('records the chosen reason and both notifications',
      (WidgetTester tester) async {
    final RecordingSchoolRepository repository = RecordingSchoolRepository();
    final ProviderContainer container = schoolContainer(repository: repository);
    await pumpAbsence(tester, container);

    await tester.tap(find.byKey(const ValueKey<String>('absence-reason-travel')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('absence-notify-school')));
    await tester.pump();
    await tester.ensureVisible(find.byKey(const ValueKey<String>('absence-submit')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('absence-submit')));
    await tester.pumpAndSettle();

    expect(repository.absenceDrafts, hasLength(1));
    final AbsenceDraft draft = repository.absenceDrafts.single;
    expect(draft.studentId, youssefId);
    expect(draft.reason, AbsenceReason.travel);
    expect(draft.notifySchool, isFalse);
    expect(draft.notifyMatron, isTrue);
    expect(draft.date, dateOnly(DateTime.now()));
  });

  testWidgets('«سبب آخر» without a note is refused with a visible message',
      (WidgetTester tester) async {
    final RecordingSchoolRepository repository = RecordingSchoolRepository();
    final ProviderContainer container = schoolContainer(repository: repository);
    await pumpAbsence(tester, container);

    await tester.tap(find.byKey(const ValueKey<String>('absence-reason-other')));
    await tester.pump();
    await tester.ensureVisible(find.byKey(const ValueKey<String>('absence-submit')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('absence-submit')));
    await tester.pumpAndSettle();

    expect(find.textContaining('اكتب سبب الغياب'), findsOneWidget);
    expect(repository.absenceDrafts, isEmpty);
  });

  testWidgets('an existing notice for the day is shown before overwriting it',
      (WidgetTester tester) async {
    DemoStore.instance.addAbsenceReport(
      AbsenceReport(
        id: 'abs-test-sara',
        studentId: saraId,
        guardianId: DemoStore.riderId,
        date: dateOnly(DateTime.now()),
        reason: AbsenceReason.sick,
      ),
    );
    final ProviderContainer container = schoolContainer();
    await pumpAbsence(tester, container, studentId: saraId);

    expect(find.byKey(const ValueKey<String>('absence-existing')), findsOneWidget);
    expect(find.text('سارة أحمد'), findsOneWidget);
  });

  testWidgets('a day without a notice shows no warning',
      (WidgetTester tester) async {
    final ProviderContainer container = schoolContainer();
    await pumpAbsence(tester, container, studentId: omarId);

    expect(find.byKey(const ValueKey<String>('absence-existing')), findsNothing);
    expect(find.text('عمر سامي'), findsOneWidget);
  });

  testWidgets('an unknown child shows an empty state', (WidgetTester tester) async {
    final ProviderContainer container = schoolContainer();
    await pumpAbsence(tester, container, studentId: 'not-a-student');

    expect(find.text('الطالب غير موجود'), findsOneWidget);
  });

  testWidgets('a failing read offers a retry', (WidgetTester tester) async {
    final ProviderContainer container = schoolContainer(
      repository: FailingSchoolRepository(failStudent: true),
    );
    await pumpAbsence(tester, container);

    expect(find.text('تعذّر تحميل بيانات الطالب.'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('retry-button')), findsOneWidget);
  });
}
