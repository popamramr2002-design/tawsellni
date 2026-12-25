@Tags(<String>['golden'])
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';
import 'package:tawsellni/features/kitchens/presentation/kitchen_cart_screen.dart';
import 'package:tawsellni/features/kitchens/presentation/kitchen_checkout_screen.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';

import '../support/grocery_harness.dart';
import 'golden_harness.dart';

void main() {
  setUpAll(loadGoldenFonts);

  const Kitchen kitchen = Kitchen(
    id: 'k-1',
    name: 'مطبخ أم ياسين',
    area: 'فيصل',
    minOrder: 50,
    deliveryFee: 15,
    serviceFee: 3,
  );

  KitchenDish dish(String id, String name, double price, String unit) =>
      KitchenDish(
        id: id,
        kitchenId: 'k-1',
        name: name,
        price: price,
        unit: unit,
        section: 'أكل بيتي',
      );

  Future<ProviderContainer> pump(
      WidgetTester tester, Widget screen, double width) async {
    tester.view.physicalSize = Size(width, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final ProviderContainer container = groceryContainer(
      extraOverrides: <Override>[
        kitchenProvider.overrideWith((Ref ref, String id) async => kitchen),
      ],
    );
    final KitchenCartController cart =
        container.read(kitchenCartProvider.notifier);
    final List<KitchenDish> dishes = <KitchenDish>[
      dish('d-1', 'محشي ورق عنب', 120, 'كيلو'),
      dish('d-2', 'بامية باللحمة', 95, 'كيلو'),
      dish('d-3', 'كفتة مشوية', 140, 'كيلو'),
      dish('d-4', 'أرز بالشعرية', 40, 'كيلو'),
    ];
    for (int i = 0; i < 4; i++) {
      cart.add(dishes[i], kitchenName: kitchen.name, qty: i == 0 ? 2 : 1);
    }
    await tester.pumpWidget(groceryRouterApp(screen, container));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    return container;
  }

  for (final double w in <double>[360, 390]) {
    testWidgets('cart at $w', (WidgetTester tester) async {
      await pump(tester, const KitchenCartScreen(), w);
      await expectLater(find.byType(KitchenCartScreen),
          matchesGoldenFile('baselines/flow_cart_${w.toInt()}.png'));
    });
    testWidgets('checkout at $w', (WidgetTester tester) async {
      await pump(tester, const KitchenCheckoutScreen(), w);
      await expectLater(find.byType(KitchenCheckoutScreen),
          matchesGoldenFile('baselines/flow_checkout_${w.toInt()}.png'));
    });
  }
}
