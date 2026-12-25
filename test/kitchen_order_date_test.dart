import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';
import 'package:tawsellni/features/kitchens/presentation/kitchen_order_screen.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';

import 'support/grocery_harness.dart';

/// The receipt's «التاريخ والوقت» line.
///
/// It printed a dash for an order that had a date, and the dash is what a
/// reader takes for missing data — so this pins the two cases: a real
/// `created_at` prints a date, and only an order genuinely without one shows
/// the dash.
void main() {
  setUpAll(() => initializeDateFormatting('ar', null));

  KitchenOrder order(DateTime? createdAt) => KitchenOrder(
        id: 'o-1',
        userId: 'u-1',
        kitchenId: 'k-1',
        status: KitchenOrderStatus.pending,
        total: 100,
        subtotal: 82,
        deliveryFee: 15,
        serviceFee: 3,
        paymentMethod: 'cash',
        createdAt: createdAt,
        items: const <KitchenOrderItem>[],
        address: const KitchenAddress(
            id: 'a-1', label: 'البيت', details: '12 شارع 9', phone: '0100'),
      );

  Future<void> pump(WidgetTester tester, KitchenOrder value) async {
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final ProviderContainer container = groceryContainer(
      extraOverrides: <Override>[
        kitchenProvider.overrideWith((Ref ref, String id) async => null),
        kitchenOrderProvider.overrideWith(
            (ref, String id) => Stream<KitchenOrder?>.value(value)),
      ],
    );
    await tester.pumpWidget(
        groceryRouterApp(const KitchenOrderScreen(orderId: 'o-1'), container));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('an order with a date prints the date, not a dash',
      (WidgetTester tester) async {
    await pump(tester, order(DateTime(2026, 12, 25, 13, 42)));
    expect(find.text('—'), findsNothing);
    expect(find.textContaining('2026'), findsWidgets);
  });

  testWidgets('an order with no date says so with the dash',
      (WidgetTester tester) async {
    await pump(tester, order(null));
    expect(find.text('—'), findsOneWidget);
  });
}
