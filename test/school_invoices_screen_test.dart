import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/utils/formatters.dart';
import 'package:tawsellni/features/school/presentation/invoices_screen.dart';

import 'support/school_harness.dart';

Future<void> pumpInvoices(WidgetTester tester, ProviderContainer container) async {
  useTallScreen(tester, height: 2200);
  await tester.pumpWidget(schoolRouterApp(const InvoicesScreen(), container));
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('lists every bill and the amount still due',
      (WidgetTester tester) async {
    final ProviderContainer container = schoolContainer();
    await pumpInvoices(tester, container);

    expect(find.byKey(const ValueKey<String>(InvoicesScreen.screenKey)), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('invoices-total-due')), findsOneWidget);
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey<String>('invoices-total-due')))
          .data,
      Money.label(2628),
    );
    expect(find.byKey(const ValueKey<String>('invoice-card-inv-youssef-nov')),
        findsOneWidget);
    expect(find.byKey(const ValueKey<String>('invoice-card-inv-youssef-oct')),
        findsOneWidget);
  });

  testWidgets('an unpaid bill past its date reads as overdue',
      (WidgetTester tester) async {
    final ProviderContainer container = schoolContainer();
    await pumpInvoices(tester, container);

    expect(find.text('متأخرة ٦ يومًا'), findsOneWidget);
  });

  testWidgets('the unpaid filter hides paid bills', (WidgetTester tester) async {
    final ProviderContainer container = schoolContainer();
    await pumpInvoices(tester, container);

    await tester.tap(find.byKey(const ValueKey<String>('invoice-filter-unpaid')));
    await tester.pump();

    expect(find.byKey(const ValueKey<String>('invoice-card-inv-youssef-oct')),
        findsNothing);
    expect(find.byKey(const ValueKey<String>('invoice-card-inv-youssef-nov')),
        findsOneWidget);
    expect(find.byKey(const ValueKey<String>('invoice-pay-inv-youssef-nov')),
        findsOneWidget);
  });

  testWidgets('the paid filter shows only settled bills', (WidgetTester tester) async {
    final ProviderContainer container = schoolContainer();
    await pumpInvoices(tester, container);

    await tester.tap(find.byKey(const ValueKey<String>('invoice-filter-paid')));
    await tester.pump();

    expect(find.byKey(const ValueKey<String>('invoice-card-inv-youssef-oct')),
        findsOneWidget);
    expect(find.byKey(const ValueKey<String>('invoice-pay-inv-youssef-oct')), findsNothing);
  });

  testWidgets('paying the oldest bill opens the sheet and settles it',
      (WidgetTester tester) async {
    final ProviderContainer container = schoolContainer();
    await pumpInvoices(tester, container);

    await tester.ensureVisible(
      find.byKey(const ValueKey<String>('invoice-pay-inv-omar-oct')),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('invoice-pay-inv-omar-oct')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('invoice-method-wallet')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('invoice-method-wallet')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('invoice-confirm-pay')));
    await tester.pumpAndSettle();
    await tester.pump();

    // 2628 − 900 settled from the wallet.
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey<String>('invoices-total-due')))
          .data,
      Money.label(1728),
    );
  });

  testWidgets('no bills is an empty state', (WidgetTester tester) async {
    final ProviderContainer container =
        schoolContainer(repository: EmptySchoolRepository());
    await pumpInvoices(tester, container);

    expect(find.text('لا فواتير بعد'), findsOneWidget);
  });

  testWidgets('a failing read shows the error state and retries',
      (WidgetTester tester) async {
    final ProviderContainer container = schoolContainer(
      repository: FailingSchoolRepository(failInvoices: true),
    );
    await pumpInvoices(tester, container);

    expect(find.text('تعذّر تحميل الفواتير.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('retry-button')));
    await tester.pump();
    expect(find.text('تعذّر تحميل الفواتير.'), findsOneWidget);
  });

  testWidgets('a bill shows the discount it already received',
      (WidgetTester tester) async {
    final ProviderContainer container = schoolContainer();
    await pumpInvoices(tester, container);

    expect(find.textContaining('خصم'), findsWidgets);
    expect(find.textContaining(Money.label(864)), findsWidgets);
  });
}
