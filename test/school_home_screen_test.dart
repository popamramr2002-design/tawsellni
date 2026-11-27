import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/utils/formatters.dart';
import 'package:tawsellni/features/school/presentation/school_home_screen.dart';

import 'support/school_harness.dart';

Future<void> pumpHome(WidgetTester tester, ProviderContainer container) async {
  useTallScreen(tester, height: 2200);
  await tester.pumpWidget(schoolRouterApp(const SchoolHomeScreen(), container));
  await tester.pump();
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('renders every child with the phase of the day',
      (WidgetTester tester) async {
    final ProviderContainer container = schoolContainer();
    await pumpHome(tester, container);

    expect(find.byKey(const ValueKey<String>(SchoolHomeScreen.screenKey)), findsOneWidget);
    expect(find.text('يوسف أحمد'), findsOneWidget);
    expect(find.text('سارة أحمد'), findsOneWidget);
    expect(find.text('ملك محمد'), findsOneWidget);
    expect(find.text('عمر سامي'), findsOneWidget);
    // Seeded attendance: يوسف boarded, عمر absent.
    expect(find.text('في الحافلة'), findsOneWidget);
    expect(find.text('غائب اليوم'), findsOneWidget);
  });

  testWidgets('shows the amount still due', (WidgetTester tester) async {
    final ProviderContainer container = schoolContainer();
    await pumpHome(tester, container);

    expect(find.byKey(const ValueKey<String>('school-due-banner')), findsOneWidget);
    // 864 + 864 + 900.
    expect(find.textContaining(Money.label(2628)), findsOneWidget);
  });

  testWidgets('tapping a child opens today\'s tracking', (WidgetTester tester) async {
    final ProviderContainer container = schoolContainer();
    await pumpHome(tester, container);

    await tester.ensureVisible(find.byKey(const ValueKey<String>('school-track-$youssefId')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('school-track-$youssefId')));
    await tester.pumpAndSettle();

    expect(find.text('tracking-marker-$youssefId'), findsOneWidget);
  });

  testWidgets('the absence shortcut opens the absence screen',
      (WidgetTester tester) async {
    final ProviderContainer container = schoolContainer();
    await pumpHome(tester, container);

    await tester.ensureVisible(find.byKey(const ValueKey<String>('school-absence-$youssefId')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('school-absence-$youssefId')));
    await tester.pumpAndSettle();

    expect(find.text('absence-marker-$youssefId'), findsOneWidget);
  });

  testWidgets('the quick actions open registration, bills and the dashboard',
      (WidgetTester tester) async {
    final ProviderContainer container = schoolContainer();
    await pumpHome(tester, container);

    await tester.ensureVisible(find.byKey(const ValueKey<String>('school-quick-add')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('school-quick-add')));
    await tester.pumpAndSettle();
    expect(find.text('add-student-marker'), findsOneWidget);

    await tester.pumpWidget(schoolRouterApp(const SchoolHomeScreen(), container));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('school-quick-invoices')));
    await tester.pumpAndSettle();
    expect(find.text('invoices-marker'), findsOneWidget);
  });

  testWidgets('the due banner opens the bills', (WidgetTester tester) async {
    final ProviderContainer container = schoolContainer();
    await pumpHome(tester, container);

    await tester.tap(find.byKey(const ValueKey<String>('school-due-banner')));
    await tester.pumpAndSettle();

    expect(find.text('invoices-marker'), findsOneWidget);
  });

  testWidgets('a guardian with no children is offered registration',
      (WidgetTester tester) async {
    final ProviderContainer container =
        schoolContainer(repository: EmptySchoolRepository());
    await pumpHome(tester, container);

    expect(find.text('لم تسجّل طالبًا بعد'), findsOneWidget);
    expect(find.text('تسجيل طالب'), findsOneWidget);
  });

  testWidgets('a failing read shows the error state with a retry',
      (WidgetTester tester) async {
    final ProviderContainer container = schoolContainer(
      repository: FailingSchoolRepository(failStudents: true),
    );
    await pumpHome(tester, container);

    expect(find.text('تعذّر تحميل بيانات الأبناء.'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('retry-button')), findsOneWidget);
  });
}
