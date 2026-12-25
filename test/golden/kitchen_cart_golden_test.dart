@Tags(<String>['golden'])
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';
import 'package:tawsellni/features/kitchens/presentation/kitchen_cart_screen.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';

import '../support/grocery_harness.dart';
import 'golden_harness.dart';

/// The kitchen cart at the size the customer holds it.
///
/// The pass condition is not that the total row exists in the tree — it does —
/// but that «الإجمالي» is on screen **without scrolling**, above the checkout
/// button, with a basket of several lines. A customer who pays without seeing
/// the total is the same failure as a missing one.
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

  Future<ProviderContainer> pumpCart(WidgetTester tester, int lines) async {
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
    for (int i = 0; i < lines; i++) {
      cart.add(dishes[i], kitchenName: kitchen.name, qty: i == 0 ? 2 : 1);
    }
    await tester
        .pumpWidget(groceryRouterApp(const KitchenCartScreen(), container));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    return container;
  }

  testWidgets('kitchen cart — four lines at 390', (WidgetTester tester) async {
    // 390 wide, the phone the user is on.
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await pumpCart(tester, 4);

    // The point of this golden is not that the rows exist but that a customer
    // can see all three at once on a 390×844 phone: the total, the coupon field
    // and the button. Anything below 844 is a scroll away, which is the defect
    // the user reported.
    // `hitTestable` is the part that matters: a widget inside a scroll view is
    // laid out and has a rect even when it is scrolled out of sight, so a rect
    // check alone passes for something the customer cannot see.
    void onScreen(Finder finder, String what) {
      expect(finder, findsOneWidget, reason: '$what is missing');
      expect(finder.hitTestable(), findsOneWidget,
          reason: '$what must be on screen without scrolling');
    }

    onScreen(
        find.byKey(const ValueKey<String>('kitchen-cart-total')), 'الإجمالي');
    onScreen(find.byKey(const ValueKey<String>('kitchen-coupon-field')),
        'the coupon field');
    onScreen(find.byKey(const ValueKey<String>('kitchen-cart-checkout')),
        'the checkout button');

    await expectLater(
      find.byType(KitchenCartScreen),
      matchesGoldenFile('baselines/kitchen_cart_390.png'),
    );
  });
}
