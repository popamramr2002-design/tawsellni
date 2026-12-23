import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/features/grocery/data/cart_storage.dart';
import 'package:tawsellni/features/grocery/data/demo_grocery_repository.dart';
import 'package:tawsellni/features/grocery/domain/entities/cart_model.dart';
import 'package:tawsellni/features/grocery/domain/entities/product_model.dart';
import 'package:tawsellni/features/grocery/presentation/cart_screen.dart';
import 'package:tawsellni/features/grocery/providers/grocery_providers.dart';

import 'support/grocery_harness.dart';

GroceryProduct demo(String id) =>
    DemoGroceryRepository.demoProducts.firstWhere((GroceryProduct p) => p.id == id);

Future<ProviderContainer> pumpCart(WidgetTester tester, ProviderContainer container) async {
  useTallScreen(tester, height: 2000);
  await tester.pumpWidget(groceryRouterApp(const CartScreen(), container));
  await tester.pump();
  return container;
}

void main() {
  testWidgets('an empty cart offers the catalogue', (WidgetTester tester) async {
    final ProviderContainer container = groceryContainer();
    await pumpCart(tester, container);

    expect(find.text('سلتك فارغة'), findsOneWidget);
    expect(find.text('تسوق الآن'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('cart-checkout')), findsNothing);
  });

  testWidgets('lines, quantities and totals are rendered', (WidgetTester tester) async {
    final ProviderContainer container = groceryContainer();
    container.read(groceryCartProvider.notifier).add(demo(tomatoId), qty: 2);
    container.read(groceryCartProvider.notifier).add(demo('gp-baladi-bread'));
    await pumpCart(tester, container);

    expect(find.byKey(const ValueKey<String>('cart-line-$tomatoId')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('cart-line-gp-baladi-bread')), findsOneWidget);
    // 18.5 × 2 + 10 = 47; + 15 delivery + 0 service (طازة's fee).
    expect(
      tester.widget<Text>(find.byKey(const ValueKey<String>('cart-subtotal'))).data,
      '47 ج.م',
    );
    expect(
      tester.widget<Text>(find.byKey(const ValueKey<String>('cart-total'))).data,
      '62 ج.م',
    );
  });

  testWidgets('the line stepper increments and updates the total',
      (WidgetTester tester) async {
    final ProviderContainer container = groceryContainer();
    container.read(groceryCartProvider.notifier).add(demo(tomatoId), qty: 1);
    await pumpCart(tester, container);

    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey<String>('cart-line-$tomatoId')),
        matching: find.byKey(const ValueKey<String>('quantity-plus')),
      ),
    );
    await tester.pump();

    expect(container.read(groceryCartProvider).qtyOf(tomatoId), 2);
    // 18.5 × 2 = 37, plus 15 delivery and 0 service.
    expect(
      tester.widget<Text>(find.byKey(const ValueKey<String>('cart-total'))).data,
      '52 ج.م',
    );
  });

  testWidgets('removing a line empties the cart', (WidgetTester tester) async {
    final ProviderContainer container = groceryContainer();
    container.read(groceryCartProvider.notifier).add(demo(tomatoId));
    await pumpCart(tester, container);

    await tester.tap(find.byKey(const ValueKey<String>('cart-remove-$tomatoId')));
    await tester.pump();

    expect(container.read(groceryCartProvider).isEmpty, isTrue);
    expect(find.text('سلتك فارغة'), findsOneWidget);
  });

  testWidgets('a valid coupon is applied and discounted', (WidgetTester tester) async {
    final ProviderContainer container = groceryContainer();
    container.read(groceryCartProvider.notifier).add(demo(tomatoId), qty: 6); // 111
    await pumpCart(tester, container);

    await tester.enterText(find.byKey(const ValueKey<String>('cart-coupon-field')), 'tawsel10');
    await tester.tap(find.byKey(const ValueKey<String>('cart-coupon-apply')));
    await tester.pump();
    await tester.pump();

    expect(container.read(appliedCouponProvider)?.code, 'TAWSEL10');
    expect(find.byKey(const ValueKey<String>('cart-coupon-chip')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey<String>('cart-discount'))).data,
      '- 11.10 ج.م',
    );
  });

  testWidgets('an unknown coupon is rejected', (WidgetTester tester) async {
    final ProviderContainer container = groceryContainer();
    container.read(groceryCartProvider.notifier).add(demo(tomatoId), qty: 6);
    await pumpCart(tester, container);

    await tester.enterText(find.byKey(const ValueKey<String>('cart-coupon-field')), 'NOPE');
    await tester.tap(find.byKey(const ValueKey<String>('cart-coupon-apply')));
    await tester.pump();
    await tester.pump();

    expect(find.text('الكود غير صحيح'), findsOneWidget);
    expect(container.read(appliedCouponProvider), isNull);
  });

  testWidgets('a coupon below its minimum order is rejected with the reason',
      (WidgetTester tester) async {
    final ProviderContainer container = groceryContainer();
    container.read(groceryCartProvider.notifier).add(demo(tomatoId)); // 18.5
    await pumpCart(tester, container);

    await tester.enterText(find.byKey(const ValueKey<String>('cart-coupon-field')), 'TAWSEL10');
    await tester.tap(find.byKey(const ValueKey<String>('cart-coupon-apply')));
    await tester.pump();
    await tester.pump();

    expect(find.textContaining('100'), findsOneWidget);
    expect(container.read(appliedCouponProvider), isNull);
  });

  testWidgets('the checkout CTA opens /checkout', (WidgetTester tester) async {
    final ProviderContainer container = groceryContainer();
    container.read(groceryCartProvider.notifier).add(demo(tomatoId));
    await pumpCart(tester, container);

    await tester.tap(find.byKey(const ValueKey<String>('cart-checkout')));
    await tester.pumpAndSettle();

    expect(find.text('checkout-marker'), findsOneWidget);
  });

  testWidgets('every mutation is written to cart storage', (WidgetTester tester) async {
    final MemoryCartStorage storage = MemoryCartStorage();
    final ProviderContainer container = groceryContainer(storage: storage);
    await pumpCart(tester, container);

    container.read(groceryCartProvider.notifier).add(demo(tomatoId), qty: 2);
    await tester.pump();

    expect(storage.raw, isNotNull);
    expect(GroceryCart.decode(storage.raw!)?.qtyOf(tomatoId), 2);
  });

  testWidgets('a stored cart is restored on the next launch', (WidgetTester tester) async {
    final MemoryCartStorage storage = MemoryCartStorage(
      const GroceryCart().add(demo(milkId), qty: 3).encode(),
    );
    final ProviderContainer container = groceryContainer(storage: storage);

    expect(container.read(groceryCartProvider).isEmpty, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();

    expect(container.read(groceryCartProvider).qtyOf(milkId), 3);
  });
}
