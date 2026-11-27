import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/demo/demo_store.dart';
import 'package:tawsellni/core/utils/formatters.dart';
import 'package:tawsellni/features/school/domain/entities/student_models.dart';
import 'package:tawsellni/features/school/presentation/add_student_screen.dart';
import 'package:tawsellni/features/school/presentation/providers/school_providers.dart';

import 'support/school_harness.dart';

Future<void> pumpAddStudent(
  WidgetTester tester,
  ProviderContainer container,
) async {
  useTallScreen(tester, height: 2400);
  await tester.pumpWidget(schoolRouterApp(const AddStudentScreen(), container));
  await tester.pump();
  await tester.pump();
}

Future<void> tapSave(WidgetTester tester) async {
  await tester.ensureVisible(find.byKey(const ValueKey<String>('student-save')));
  await tester.pump();
  await tester.tap(find.byKey(const ValueKey<String>('student-save')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('collects the child, the school and the emergency contact',
      (WidgetTester tester) async {
    final ProviderContainer container = schoolContainer();
    await pumpAddStudent(tester, container);

    expect(
      find.byKey(const ValueKey<String>(AddStudentScreen.screenKey)),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey<String>('student-name')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('student-school')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('student-pickup')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('student-contact-0')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('student-plan-monthly')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('student-gender-male')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('student-gender-female')), findsOneWidget);
  });

  testWidgets('choosing a school fixes the monthly price and the plan total',
      (WidgetTester tester) async {
    final ProviderContainer container = schoolContainer();
    await pumpAddStudent(tester, container);

    await tester.tap(find.byKey(const ValueKey<String>('student-school')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('school-option-school-nile')));
    await tester.pumpAndSettle();

    expect(find.text('مدرسة النيل الدولية'), findsOneWidget);
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey<String>('student-plan-total')))
          .data,
      contains(Money.label(demoLine(youssefLineId).monthlyPrice)),
    );
  });

  testWidgets('the gender chips start unselected and toggle off again',
      (WidgetTester tester) async {
    final ProviderContainer container = schoolContainer();
    await pumpAddStudent(tester, container);

    ChoiceChip chip(String key) =>
        tester.widget<ChoiceChip>(find.byKey(ValueKey<String>(key)));

    expect(chip('student-gender-male').selected, isFalse);
    expect(chip('student-gender-female').selected, isFalse);

    await tester.tap(find.byKey(const ValueKey<String>('student-gender-female')));
    await tester.pumpAndSettle();

    expect(chip('student-gender-female').selected, isTrue);
    expect(chip('student-gender-male').selected, isFalse);

    await tester.tap(find.byKey(const ValueKey<String>('student-gender-female')));
    await tester.pumpAndSettle();

    expect(chip('student-gender-female').selected, isFalse);
  });

  testWidgets('saving without a school says why', (WidgetTester tester) async {
    final ProviderContainer container = schoolContainer();
    await pumpAddStudent(tester, container);

    await tapSave(tester);

    expect(find.text('اختر المدرسة أولًا.'), findsOneWidget);
  });

  testWidgets('saving without a pickup point is refused', (WidgetTester tester) async {
    final ProviderContainer container = schoolContainer();
    await pumpAddStudent(tester, container);

    await tester.tap(find.byKey(const ValueKey<String>('student-school')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('school-option-school-nile')));
    await tester.pumpAndSettle();
    await tapSave(tester);

    expect(find.textContaining('مكان سكن'), findsOneWidget);
  });

  test('the controller saves a complete draft and refreshes the lists', () async {
    final RecordingSchoolRepository repository = RecordingSchoolRepository();
    final ProviderContainer container = schoolContainer(repository: repository);
    container.listen(studentTripsProvider, (_, __) {});

    const StudentDraft draft = StudentDraft(
      guardianId: DemoStore.riderId,
      name: 'طفل جديد',
      grade: 'الأول',
      schoolId: 'school-nile',
      schoolName: 'مدرسة النيل الدولية',
      plan: InvoicePeriod.monthly,
      lineId: youssefLineId,
      gender: 'female',
      pickupLat: 30.01,
      pickupLng: 31.24,
      pickupAddress: 'شارع 9',
      emergencyContacts: <EmergencyContact>[
        EmergencyContact(name: 'أحمد', phone: '01012345678'),
      ],
    );

    final Student? saved =
        await container.read(addStudentProvider.notifier).submit(draft);

    expect(saved, isNotNull);
    expect(saved!.name, 'طفل جديد');
    expect(saved.gender, 'female');
    expect(repository.studentDrafts.single.name, 'طفل جديد');
    expect(repository.studentDrafts.single.gender, 'female');
    expect(DemoStore.instance.studentById(saved.id)?.name, 'طفل جديد');
    expect(DemoStore.instance.studentById(saved.id)?.gender, 'female');
  });

  test('the controller reports the validation message of a bad draft', () async {
    final RecordingSchoolRepository repository = RecordingSchoolRepository();
    final ProviderContainer container = schoolContainer(repository: repository);

    const StudentDraft draft = StudentDraft(
      guardianId: DemoStore.riderId,
      name: 'طفل',
      grade: 'الأول',
      schoolId: 'school-nile',
      schoolName: 'النيل',
      plan: InvoicePeriod.monthly,
      emergencyContacts: <EmergencyContact>[],
    );

    final Student? saved =
        await container.read(addStudentProvider.notifier).submit(draft);

    expect(saved, isNull);
    expect(container.read(addStudentProvider).error, isNotNull);
    expect(repository.studentDrafts, isEmpty);
  });
}
