@Tags(<String>['golden'])
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';
import 'package:tawsellni/features/kitchens/presentation/kitchen_order_screen.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';

import '../support/grocery_harness.dart';
import 'golden_harness.dart';

/// The receipt on the order a customer keeps: a table of what was bought, the
/// money, and how it was paid — at 390 wide, where the five columns have the
/// least room to breathe.
void main() {
  setUpAll(() async {
    await loadGoldenFonts();
    // The receipt prints the order's time through `Dates.full`, whose words come
    // from the `ar` locale.
    await initializeDateFormatting('ar', null);
  });

  final KitchenOrder order = KitchenOrder(
    id: '4f2a91c8-1b7e-4f0a-9a3e-2d6c8b1f7a21',
    userId: 'demo-customer-1',
    kitchenId: 'k-1',
    status: KitchenOrderStatus.delivered,
    customerName: 'عمرو',
    subtotal: 515,
    deliveryFee: 15,
    serviceFee: 3,
    discount: 0,
    total: 533,
    paymentMethod: 'cash',
    createdAt: DateTime(2026, 12, 25, 13, 40),
    address: const KitchenAddress(
      id: 'a-1',
      label: 'البيت',
      details: '١٢ شارع الملك فيصل، فيصل، الجيزة',
      phone: '01148414661',
      lat: 30.0067,
      lng: 31.1746,
    ),
    items: <KitchenOrderItem>[
      const KitchenOrderItem(
        dishId: 'd-1',
        name: 'محشي ورق عنب',
        unit: 'كيلو',
        qty: 2,
        unitPrice: 120,
      ),
      const KitchenOrderItem(
        dishId: 'd-2',
        name: 'بامية باللحمة',
        unit: 'كيلو',
        qty: 1,
        unitPrice: 95,
      ),
      const KitchenOrderItem(
        dishId: 'd-3',
        name: 'كفتة مشوية',
        unit: 'كيلو',
        qty: 1,
        unitPrice: 140,
      ),
      const KitchenOrderItem(
        dishId: 'd-4',
        name: 'أرز بالشعرية',
        unit: 'طبق',
        qty: 1,
        unitPrice: 40,
      ),
    ],
  );

  testWidgets('kitchen receipt — the order at 390',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final ProviderContainer container = groceryContainer(
      extraOverrides: <Override>[
        kitchenOrderProvider(order.id)
            .overrideWith((Ref ref) => Stream<KitchenOrder?>.value(order)),
        kitchenProvider('k-1').overrideWith(
          (Ref ref) async => const Kitchen(
            id: 'k-1',
            name: 'مطبخ أم ياسين',
            area: 'فيصل',
          ),
        ),
      ],
    );
    // The only golden that builds its tree through `groceryRouterApp` rather
    // than `useGoldenScreen`, so it sets the shadow flag itself.
    debugDisableShadows = false;
    addTearDown(() => debugDisableShadows = true);
    await tester.pumpWidget(
      groceryRouterApp(KitchenOrderScreen(orderId: order.id), container),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await expectLater(
      find.byType(KitchenOrderScreen),
      matchesGoldenFile('baselines/kitchen_receipt_390.png'),
    );
  });
}
