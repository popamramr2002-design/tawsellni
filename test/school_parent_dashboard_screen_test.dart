import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/utils/formatters.dart';
import 'package:tawsellni/features/school/presentation/parent_dashboard_screen.dart';

import 'support/school_harness.dart';

Future<void> pumpDashboard(
  WidgetTester tester,
  ProviderContainer container,
) async {
  useTallScreen(tester, height: 2400);
  await tester.pumpWidget(
    schoolRouterApp(const ParentDashboardScreen(), container),
  );
  await tester.pump();
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('summarises the due amount and every child',
      (WidgetTester tester) async {
    final ProviderContainer container = schoolContainer();
    await pumpDashboard(tester, container);

    expect(
      find.byKey(const ValueKey<String>(ParentDashboardScreen.screenKey)),
      findsOneWidget,
    );
    expect(
      tester.widget<Text>(find.byKey(const ValueKey<String>('parent-due-total'))).data,
      Money.label(2628),
    );
    expect(find.byKey(const ValueKey<String>('parent-child-$youssefId')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('parent-child-$omarId')), findsOneWidget);
  });

  testWidgets('lists the latest absence notices', (WidgetTester tester) async {
    final ProviderContainer container = schoolContainer();
    await pumpDashboard(tester, container);

    expect(find.text('آخر بلاغات الغياب'), findsOneWidget);
    expect(find.textContaining('عمر سامي'), findsWidgets);
    expect(
      find.byKey(const ValueKey<String>('parent-absence-report-abs-omar-1')),
      findsOneWidget,
    );
  });

  testWidgets('the chat action carries the line of that child',
      (WidgetTester tester) async {
    final ProviderContainer container = schoolContainer();
    await pumpDashboard(tester, container);

    await tester.ensureVisible(
      find.byKey(const ValueKey<String>('parent-chat-$youssefId')),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('parent-chat-$youssefId')));
    await tester.pumpAndSettle();

    expect(find.text('chat-marker-$youssefLineId'), findsOneWidget);
  });

  testWidgets('the tracking action opens the child day', (WidgetTester tester) async {
    final ProviderContainer container = schoolContainer();
    await pumpDashboard(tester, container);

    await tester.ensureVisible(
      find.byKey(const ValueKey<String>('parent-track-$youssefId')),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('parent-track-$youssefId')));
    await tester.pumpAndSettle();

    expect(find.text('tracking-marker-$youssefId'), findsOneWidget);
  });

  testWidgets('registration and bills are one tap away', (WidgetTester tester) async {
    final ProviderContainer container = schoolContainer();
    await pumpDashboard(tester, container);

    await tester.tap(find.byKey(const ValueKey<String>('parent-add-child')));
    await tester.pumpAndSettle();
    expect(find.text('add-student-marker'), findsOneWidget);

    await tester.pumpWidget(
      schoolRouterApp(const ParentDashboardScreen(), container),
    );
    await tester.pump();
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('parent-invoices-cta')));
    await tester.pumpAndSettle();
    expect(find.text('invoices-marker'), findsOneWidget);
  });

  testWidgets('a guardian with no children is offered registration',
      (WidgetTester tester) async {
    final ProviderContainer container =
        schoolContainer(repository: EmptySchoolRepository());
    await pumpDashboard(tester, container);

    expect(find.text('لا أبناء مسجّلين'), findsOneWidget);
  });

  testWidgets('a failing read shows the error state', (WidgetTester tester) async {
    final ProviderContainer container = schoolContainer(
      repository: FailingSchoolRepository(failStudents: true),
    );
    await pumpDashboard(tester, container);

    expect(find.text('تعذّر تحميل لوحة ولي الأمر.'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('retry-button')), findsOneWidget);
  });
}
