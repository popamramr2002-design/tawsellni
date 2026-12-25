@Tags(<String>['golden'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/features/captain/presentation/screens/kitchen_delivery_screen.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_order_roles.dart';

import 'golden_harness.dart';

/// The captain's delivery card with money that is partly paid.
///
/// Two widths because the card carries a money column: the amount he collects is
/// the one number on this screen that costs money to get wrong, and a 360 render
/// is where a long amount and its label collide.
void main() {
  setUpAll(loadGoldenFonts);

  const KitchenDelivery delivery = KitchenDelivery(
    orderId: 'order-abcdef123456',
    requestId: 'req-1',
    kitchenName: 'مطبخ أم ياسين',
    pickupAddress: '١٢ شارع العشرين، فيصل',
    dropAddress: '٥ شارع الجيزة، المهندسين',
    kitchenPhone: '01012345678',
    customerName: 'سارة',
    customerPhone: '01098765432',
    collectTotal: 223,
    deliveryFee: 15,
    paymentMethod: 'wallet',
    stage: KitchenDeliveryStage.toCustomer,
  );

  const KitchenDeliveryDue due = KitchenDeliveryDue(
    total: 223,
    paidAmount: 100,
    dueAmount: 123,
    dueMethod: 'cash',
    reference: 'K-0042',
  );

  for (final double width in <double>[360, 390]) {
    testWidgets('captain delivery at $width', (WidgetTester tester) async {
      useGoldenScreen(tester, width: width, height: 844);
      await tester.pumpWidget(goldenApp(
        const Scaffold(
          body: KitchenDeliveryView(delivery: delivery, due: due),
        ),
      ));
      await tester.pump();
      await expectLater(
        find.byType(KitchenDeliveryView),
        matchesGoldenFile('baselines/captain_delivery_${width.toInt()}.png'),
      );
    });
  }
}
