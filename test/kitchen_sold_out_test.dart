import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tawsellni/features/kitchens/data/demo_kitchen_repository.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_cart.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';
import 'package:tawsellni/features/kitchens/presentation/kitchen_screen.dart';
import 'package:tawsellni/features/kitchens/presentation/widgets/kitchen_widgets.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';

import 'golden/golden_harness.dart';

/// A dish the cook has marked finished cannot enter the cart.
///
/// The screens hide the control, but hiding a control is appearance. This file
/// holds the behaviour: the cart refuses the dish, the row offers no way to add
/// it, and a closed kitchen offers no add anywhere on its page.
void main() {
  setUpAll(loadGoldenFonts);

  KitchenDish dish({required bool available, String id = 'd1'}) => KitchenDish(
        id: id,
        kitchenId: 'k1',
        name: 'ملوخية',
        section: 'main',
        unit: 'كيلو',
        price: 120,
        available: available,
      );

  test('a sold-out dish never enters the cart, however it is added', () {
    const KitchenCart empty = KitchenCart();
    expect(empty.add(dish(available: false)).isEmpty, isTrue);
    // And not through the notifier either, which is what a dish page or a deep
    // link would reach.
    final ProviderContainer container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(kitchenCartProvider.notifier).add(dish(available: false));
    expect(container.read(kitchenCartProvider).isEmpty, isTrue);
  });

  testWidgets('the sold-out row offers no add control',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    useGoldenScreen(tester, width: 390, height: 844);
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        kitchenRepositoryProvider.overrideWithValue(DemoKitchenRepository()),
      ],
    );
    addTearDown(container.dispose);
    final List<Kitchen> kitchens =
        await container.read(kitchensProvider(null).future);
    final Kitchen open = kitchens.firstWhere((Kitchen k) => k.orderable);
    final List<KitchenDish> menu =
        await container.read(kitchenDishesProvider(open.id).future);
    final KitchenDish soldOut =
        menu.firstWhere((KitchenDish d) => !d.available);
    await tester.pumpWidget(
        goldenApp(KitchenScreen(kitchenId: open.id), container: container));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    final Finder row = find.byKey(ValueKey<String>('dish-${soldOut.id}'));
    expect(row, findsOneWidget);
    expect(
      find.descendant(of: row, matching: find.byType(DishAddButton)),
      findsNothing,
      reason:
          'a finished dish must not offer a control that puts it in the cart',
    );
    expect(
      find.descendant(of: row, matching: find.text('خلص دلوقتي')),
      findsOneWidget,
      reason: 'the row says why the control is missing',
    );
  });

  testWidgets('a closed kitchen offers no add anywhere',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    useGoldenScreen(tester, width: 390, height: 844);
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        kitchenRepositoryProvider.overrideWithValue(DemoKitchenRepository()),
      ],
    );
    addTearDown(container.dispose);
    final List<Kitchen> kitchens =
        await container.read(kitchensProvider(null).future);
    final Kitchen closed = kitchens.firstWhere((Kitchen k) => !k.orderable);
    await tester.pumpWidget(
        goldenApp(KitchenScreen(kitchenId: closed.id), container: container));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(DishAddButton), findsNothing);
  });
}
