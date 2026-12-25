@Tags(['golden'])
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/features/grocery/data/cart_storage.dart';
import 'package:tawsellni/features/grocery/data/demo_grocery_repository.dart';
import 'package:tawsellni/features/grocery/domain/entities/product_model.dart';
import 'package:tawsellni/features/grocery/presentation/cart_screen.dart';
import 'package:tawsellni/features/grocery/presentation/grocery_home_screen.dart';
import 'package:tawsellni/features/grocery/providers/grocery_providers.dart';

import '../support/grocery_harness.dart';
import 'golden_harness.dart';

/// Three baselines of the grocery flow: the catalogue, the catalogue when the
/// backend returns nothing (the empty-state copy, not a blank screen), and a
/// filled cart with its totals. Together with the tracking screen's own widget
/// tests these cover the paths `/grocery` walks (DEBT-015).
void main() {
  setUpAll(loadGoldenFonts);

  Future<void> pump(
      WidgetTester tester, Widget child, ProviderContainer container) async {
    await tester.pumpWidget(groceryRouterApp(child, container));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('grocery — catalogue', (WidgetTester tester) async {
    useGoldenScreen(tester);
    final ProviderContainer container = groceryContainer();
    await pump(tester, const GroceryHomeScreen(), container);
    await expectLater(
      find.byType(GroceryHomeScreen),
      matchesGoldenFile('baselines/grocery_home.png'),
    );
  });

  testWidgets('grocery — catalogue without products',
      (WidgetTester tester) async {
    useGoldenScreen(tester);
    final ProviderContainer container = groceryContainer(
      repository: FixedGroceryRepository(),
    );
    await pump(tester, const GroceryHomeScreen(), container);
    await expectLater(
      find.byType(GroceryHomeScreen),
      matchesGoldenFile('baselines/grocery_home_empty.png'),
    );
  });

  testWidgets('grocery — filled cart', (WidgetTester tester) async {
    useGoldenScreen(tester);
    final ProviderContainer container =
        groceryContainer(storage: MemoryCartStorage());
    GroceryProduct product(String id) => DemoGroceryRepository.demoProducts
        .firstWhere((GroceryProduct p) => p.id == id);
    container.read(groceryCartProvider.notifier).add(product(tomatoId), qty: 2);
    container
        .read(groceryCartProvider.notifier)
        .add(product('gp-baladi-bread'));
    await pump(tester, const CartScreen(), container);
    await expectLater(
      find.byType(CartScreen),
      matchesGoldenFile('baselines/grocery_cart.png'),
    );
  });
}
