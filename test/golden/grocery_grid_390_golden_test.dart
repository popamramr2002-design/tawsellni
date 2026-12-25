@Tags(['golden'])
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/features/grocery/data/cart_storage.dart';
import 'package:tawsellni/features/grocery/data/demo_grocery_repository.dart';
import 'package:tawsellni/features/grocery/domain/entities/product_model.dart';
import 'package:tawsellni/features/grocery/presentation/grocery_home_screen.dart';
import 'package:tawsellni/features/grocery/providers/grocery_providers.dart';

import '../support/grocery_harness.dart';
import 'golden_harness.dart';

/// The shelf at the size the owner's phone actually is.
///
/// His words were «شكل الاصناف مش حلو خالص كبيرة جداً وغير محترفة» — two cards
/// per screen, a big picture over a ten-pound item. This baseline is the
/// argument: six or more visible at once, with a basket already holding two
/// things so the counts are real rather than zero.
void main() {
  setUpAll(loadGoldenFonts);

  testWidgets('grocery shelf at 390 with a basket',
      (WidgetTester tester) async {
    useGoldenScreen(tester, width: 390, height: 844);
    final ProviderContainer container =
        groceryContainer(storage: MemoryCartStorage());
    GroceryProduct product(String id) => DemoGroceryRepository.demoProducts
        .firstWhere((GroceryProduct p) => p.id == id);
    container.read(groceryCartProvider.notifier).add(product(tomatoId), qty: 2);
    container
        .read(groceryCartProvider.notifier)
        .add(product('gp-baladi-bread'));

    await tester
        .pumpWidget(groceryRouterApp(const GroceryHomeScreen(), container));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    // The count is the point of the baseline, so it is asserted, not eyeballed.
    final Finder cards = find.byWidgetPredicate(
      (Widget w) =>
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('grocery-product-'),
    );
    expect(cards.evaluate().length, greaterThanOrEqualTo(6));

    await expectLater(
      find.byType(GroceryHomeScreen),
      matchesGoldenFile('baselines/grocery_home_390.png'),
    );
  });
}
