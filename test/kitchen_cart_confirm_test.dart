import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';
import 'package:tawsellni/features/kitchens/presentation/kitchen_cart_screen.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';

// Only the two delegates `material_ui` does not export: it carries
// GlobalMaterialLocalizations itself, and importing it twice is ambiguous.

import 'golden/golden_harness.dart';
import 'support/grocery_harness.dart';

/// A basket is the one place people tap while walking, and there is no undo.
///
/// So both destructive controls ask first, and neither changes the basket until
/// the question is answered with a yes.
void main() {
  const Kitchen kitchen = Kitchen(
    id: 'k-1',
    name: 'مطبخ أم ياسين',
    area: 'فيصل',
    minOrder: 50,
    deliveryFee: 15,
    serviceFee: 3,
  );

  KitchenDish dish(String id, String name, double price) => KitchenDish(
        id: id,
        kitchenId: 'k-1',
        name: name,
        price: price,
        unit: 'كيلو',
        section: 'أكل بيتي',
      );

  Future<ProviderContainer> pumpCart(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    tester.view.physicalSize = const Size(390, 844);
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
    cart.add(dish('d-1', 'محشي ورق عنب', 120),
        kitchenName: kitchen.name, qty: 2);
    cart.add(dish('d-2', 'بامية', 95), kitchenName: kitchen.name);
    await tester
        .pumpWidget(goldenApp(const KitchenCartScreen(), container: container));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    return container;
  }

  testWidgets('removing a line asks first, and nothing goes on a cancel',
      (WidgetTester tester) async {
    final ProviderContainer container = await pumpCart(tester);
    await tester
        .tap(find.byKey(const ValueKey<String>('kitchen-cart-remove-d-1')));
    await tester.pumpAndSettle();
    expect(find.text('تشيل الصنف ده؟'), findsOneWidget);
    expect(container.read(kitchenCartProvider).lines.length, 2,
        reason: 'the question changes nothing');
    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();
    expect(container.read(kitchenCartProvider).lines.length, 2);
  });

  testWidgets('confirming removes exactly that line',
      (WidgetTester tester) async {
    final ProviderContainer container = await pumpCart(tester);
    await tester
        .tap(find.byKey(const ValueKey<String>('kitchen-cart-remove-d-1')));
    await tester.pumpAndSettle();
    await tester.tap(
        find.byKey(const ValueKey<String>('kitchen-cart-remove-confirm-d-1')));
    await tester.pumpAndSettle();
    expect(container.read(kitchenCartProvider).lines.length, 1);
    expect(container.read(kitchenCartProvider).qtyOf('d-2'), 1);
  });

  testWidgets('emptying the basket asks first', (WidgetTester tester) async {
    final ProviderContainer container = await pumpCart(tester);
    await tester.tap(find.byKey(const ValueKey<String>('kitchen-cart-clear')));
    await tester.pumpAndSettle();
    expect(find.text('تفريغ السلة كلها؟'), findsOneWidget);
    expect(container.read(kitchenCartProvider).isNotEmpty, isTrue);
    await tester
        .tap(find.byKey(const ValueKey<String>('kitchen-cart-clear-confirm')));
    await tester.pumpAndSettle();
    expect(container.read(kitchenCartProvider).isEmpty, isTrue);
  });

  testWidgets('a line with more than one unit says what the total is made of',
      (WidgetTester tester) async {
    await pumpCart(tester);
    expect(find.byKey(const ValueKey<String>('kitchen-cart-multiplier-d-1')),
        findsOneWidget);
    expect(find.byKey(const ValueKey<String>('kitchen-cart-multiplier-d-2')),
        findsNothing);
  });
}
