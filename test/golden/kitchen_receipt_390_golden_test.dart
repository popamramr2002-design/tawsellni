@Tags(<String>['golden'])
library;

import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';
import 'package:tawsellni/features/kitchens/presentation/kitchen_receipt_screen.dart';

import 'golden_harness.dart';

/// The receipt at phone width — the screen he asked for by name.
///
/// Every line is the row the order was placed with: the dish, the unit it was
/// sold in, its price, its quantity and the line total; then the four sums; then
/// what is paid and what is still owed at the door.
KitchenOrder _order() => KitchenOrder(
      id: 'e9e3e73c-1111-2222-3333-444455556666',
      userId: 'customer-1',
      kitchenId: 'kitchen-1',
      status: KitchenOrderStatus.preparing,
      total: 223,
      subtotal: 200,
      deliveryFee: 15,
      serviceFee: 8,
      discount: 0,
      paidAmount: 100,
      dueAmount: 123,
      paymentMethod: 'cash',
      reference: 'K-0042',
      createdAt: DateTime(2026, 12, 25, 19, 5),
      items: const <KitchenOrderItem>[
        KitchenOrderItem(dishId: 'd1', name: 'كشري', qty: 2, unitPrice: 60, unit: 'طبق'),
        KitchenOrderItem(dishId: 'd2', name: 'ملوخية', qty: 1, unitPrice: 80, unit: 'كيلو'),
      ],
      address: const KitchenAddress(
        id: 'a1',
        label: 'البيت',
        details: '١٢ شارع السودان، فيصل',
      ),
    );

void main() {
  setUpAll(() async {
    await initializeDateFormatting('ar', null);
    await loadGoldenFonts();
  });

  testWidgets('the receipt at 390 carries the items, the sums and the money',
      (WidgetTester tester) async {
    useGoldenScreen(tester, width: 390, height: 900);
    await tester.pumpWidget(
      goldenApp(
        Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: KitchenReceiptPaper(order: _order(), kitchenName: 'مطبخ أم ياسين'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // The reference is the readable one, not the uuid.
    expect(find.text('K-0042'), findsOneWidget);
    expect(find.text('مطبخ أم ياسين'), findsOneWidget);
    // Each line keeps the unit it was sold in.
    expect(find.text('طبق'), findsOneWidget);
    expect(find.text('كيلو'), findsOneWidget);
    // The date carries the time once, not twice.
    expect(find.textContaining('7:05'), findsOneWidget);
    // The sums and the two halves of the money.
    // «الإجمالي» is the column heading and the total row: two, by design.
    expect(find.text('الإجمالي'), findsNWidgets(2));
    expect(find.byKey(const ValueKey<String>('receipt-total')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('receipt-due')), findsOneWidget);

    // The QR is on the page; what it decodes to is checked by decoding the
    // rendered image, not by reading a private field off the widget.
    expect(find.byKey(const ValueKey<String>('receipt-qr')), findsOneWidget);
    // The status chip sits with the order, not with the reference badge.
    expect(find.byKey(const ValueKey<String>('receipt-status')), findsOneWidget);

    await expectLater(
      find.byType(KitchenReceiptPaper),
      matchesGoldenFile('baselines/kitchen_receipt_390.png'),
    );
  });
  /// The mono copy, rendered from the same widget with its ink swapped.
  ///
  /// This is the test the owner set: if any meaning disappears when the colour
  /// goes, the mono version is wrong. It is a golden so a human can look at it,
  /// and it asserts the words are still there — the state, the two halves of the
  /// money, the method — because a chip that only says «مدفوع جزئياً» in amber is
  /// a chip that says nothing on a thermal printer.
  testWidgets('the printed receipt says the same thing without any colour',
      (WidgetTester tester) async {
    useGoldenScreen(tester, width: 390, height: 900);
    await tester.pumpWidget(
      goldenApp(
        Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: KitchenReceiptPaper(
              order: _order(),
              kitchenName: 'مطبخ أم ياسين',
              mono: true,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('مدفوع جزئياً'), findsOneWidget);
    expect(find.text('الباقي عند التسليم'), findsOneWidget);
    expect(find.text('المدفوع'), findsOneWidget);
    expect(find.text('كاش عند التسليم'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('receipt-qr')), findsOneWidget);

    await expectLater(
      find.byType(KitchenReceiptPaper),
      matchesGoldenFile('baselines/kitchen_receipt_390_mono.png'),
    );
  });

  testWidgets('the receipt at 320 does not wrap its header', (WidgetTester tester) async {
    useGoldenScreen(tester, width: 320, height: 900);
    await tester.pumpWidget(
      goldenApp(
        Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: KitchenReceiptPaper(order: _order(), kitchenName: 'مطبخ أم ياسين'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(KitchenReceiptPaper),
      matchesGoldenFile('baselines/kitchen_receipt_320.png'),
    );
  });
}
