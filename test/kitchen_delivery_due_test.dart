import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/features/captain/presentation/screens/kitchen_delivery_screen.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_order_roles.dart';

import 'golden/golden_harness.dart';

/// The captain collects the due, not the price of the food.
///
/// `kitchen_delivery_due` was written in 20270216 for this screen and nothing
/// called it, so the card printed `total`. On a part-paid order that told a
/// captain to ask for money already paid, and on a deposit it told him to ask
/// for nothing while half was still owed. These tests hold the three states.
void main() {
  setUpAll(loadGoldenFonts);

  const KitchenDelivery delivery = KitchenDelivery(
    orderId: 'order-abcdef123456',
    requestId: 'req-1',
    kitchenName: 'مطبخ أم ياسين',
    pickupAddress: '١٢ شارع العشرين، فيصل',
    dropAddress: '٥ شارع الجيزة، المهندسين',
    collectTotal: 223,
    deliveryFee: 15,
    paymentMethod: 'wallet',
    stage: KitchenDeliveryStage.toCustomer,
  );

  Future<void> pump(WidgetTester tester,
      {KitchenDeliveryDue? due, bool settled = true}) async {
    useGoldenScreen(tester, width: 390, height: 844);
    await tester.pumpWidget(goldenApp(
      Scaffold(
        body: KitchenDeliveryView(
            delivery: delivery, due: due, dueSettled: settled),
      ),
    ));
    await tester.pump();
  }

  testWidgets('the amount shown is the due, not the total',
      (WidgetTester tester) async {
    const KitchenDeliveryDue due = KitchenDeliveryDue(
      total: 223,
      paidAmount: 100,
      dueAmount: 123,
      dueMethod: 'cash',
    );
    await pump(tester, due: due);
    final Finder collect =
        find.byKey(const ValueKey<String>('kitchen-delivery-collect'));
    expect(collect, findsOneWidget);
    expect(tester.widget<Text>(collect).data, contains('123'));
    // The total is still on the card, named as the total, and it is not the
    // number under «هتحصّل».
    final Finder total =
        find.byKey(const ValueKey<String>('kitchen-delivery-total'));
    expect(total, findsOneWidget);
    expect(tester.widget<Text>(total).data, contains('223'));
    expect(
      find.byKey(const ValueKey<String>('kitchen-delivery-paid-part')),
      findsOneWidget,
      reason:
          'the paid part is named once, so the two numbers add up on screen',
    );
  });

  testWidgets('an unreadable due shows no amount at all',
      (WidgetTester tester) async {
    await pump(tester, due: null);
    expect(find.byKey(const ValueKey<String>('kitchen-delivery-collect')),
        findsNothing);
    expect(find.byKey(const ValueKey<String>('kitchen-delivery-total')),
        findsNothing);
    expect(
      find.byKey(const ValueKey<String>('kitchen-delivery-due-unreadable')),
      findsOneWidget,
    );
  });

  testWidgets('a fully paid order says 0.00 and does not invite a collection',
      (WidgetTester tester) async {
    const KitchenDeliveryDue due = KitchenDeliveryDue(
      total: 223,
      paidAmount: 223,
      dueAmount: 0,
      dueMethod: '',
    );
    await pump(tester, due: due);
    final Finder collect =
        find.byKey(const ValueKey<String>('kitchen-delivery-collect'));
    expect(collect, findsOneWidget);
    expect(tester.widget<Text>(collect).data, contains('0'));
    expect(find.byKey(const ValueKey<String>('kitchen-delivery-due-method')),
        findsNothing);
  });

  testWidgets('the title is the order reference, never a fragment of the id',
      (WidgetTester tester) async {
    await pump(
      tester,
      due: const KitchenDeliveryDue(
        total: 223,
        paidAmount: 0,
        dueAmount: 223,
        dueMethod: 'cash',
        reference: 'K-0042',
      ),
    );
    final Finder number =
        find.byKey(const ValueKey<String>('kitchen-delivery-number'));
    expect(tester.widget<Text>(number).data, contains('K-0042'));
    expect(tester.widget<Text>(number).data, isNot(contains('order-')));
  });

  testWidgets('with no reference the title names the kitchen, not an id',
      (WidgetTester tester) async {
    await pump(
      tester,
      due: const KitchenDeliveryDue(
        total: 223,
        paidAmount: 0,
        dueAmount: 223,
        dueMethod: 'cash',
      ),
    );
    final Finder number =
        find.byKey(const ValueKey<String>('kitchen-delivery-number'));
    expect(tester.widget<Text>(number).data, contains('مطبخ أم ياسين'));
    expect(
      tester.widget<Text>(number).data,
      isNot(contains('order-')),
      reason: 'a prefix of a uuid is not an order number',
    );
  });
}
