import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/widgets/buttons.dart';
import 'package:tawsellni/features/grocery/domain/entities/product_model.dart';
import 'package:tawsellni/features/grocery/presentation/product_detail_screen.dart';
import 'package:tawsellni/features/grocery/providers/grocery_providers.dart';

import 'support/grocery_harness.dart';

PrimaryButton cta(WidgetTester tester) =>
    tester.widget<PrimaryButton>(find.byKey(const ValueKey<String>('product-add-cta')));

void main() {
  testWidgets('shows the product name, price and description', (WidgetTester tester) async {
    useTallScreen(tester, height: 2200);
    final container = groceryContainer();
    await tester.pumpWidget(
      groceryRouterApp(const GroceryProductDetailScreen(productId: tomatoId), container),
    );
    await tester.pump();

    expect(find.text('طماطم بلدي'), findsOneWidget);
    expect(find.text('طازجة يوميًا من السوق'), findsOneWidget);
    expect(find.text('١٨.٥٠ ج.م'), findsOneWidget);
    expect(cta(tester).label, contains('١٨.٥٠'));
  });

  testWidgets('the stepper changes the CTA total', (WidgetTester tester) async {
    useTallScreen(tester, height: 2200);
    final container = groceryContainer();
    await tester.pumpWidget(
      groceryRouterApp(const GroceryProductDetailScreen(productId: tomatoId), container),
    );
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey<String>('quantity-plus')));
    await tester.pump();

    expect(cta(tester).label, contains('٣٧'));
  });

  testWidgets('adding with quantity 2 puts two units in the cart',
      (WidgetTester tester) async {
    useTallScreen(tester, height: 2200);
    final container = groceryContainer();
    await tester.pumpWidget(
      groceryRouterApp(const GroceryProductDetailScreen(productId: tomatoId), container),
    );
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey<String>('quantity-plus')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('product-add-cta')));
    await tester.pump();

    expect(container.read(groceryCartProvider).qtyOf(tomatoId), 2);
    expect(container.read(groceryCartProvider).itemCount, 2);
  });

  testWidgets('related products from the same aisle are offered',
      (WidgetTester tester) async {
    useTallScreen(tester, height: 2600);
    final container = groceryContainer();
    await tester.pumpWidget(
      groceryRouterApp(const GroceryProductDetailScreen(productId: tomatoId), container),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('منتجات مشابهة'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('related-product-gp-cucumber')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('related-product-$tomatoId')), findsNothing);
  });

  testWidgets('tapping a related product opens its own route',
      (WidgetTester tester) async {
    useTallScreen(tester, height: 2600);
    final container = groceryContainer();
    await tester.pumpWidget(
      groceryRouterApp(const GroceryProductDetailScreen(productId: tomatoId), container),
    );
    await tester.pump();
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey<String>('related-product-gp-cucumber')));
    await tester.pumpAndSettle();

    expect(find.text('product-marker-gp-cucumber'), findsOneWidget);
  });

  testWidgets('an out-of-stock product disables the CTA', (WidgetTester tester) async {
    useTallScreen(tester, height: 2200);
    const GroceryProduct empty = GroceryProduct(
      id: 'gp-empty',
      categoryId: 'gc-fresh',
      name: 'منتج نافد',
      price: 12,
      stock: 0,
    );
    final container = groceryContainer(
      repository: FixedGroceryRepository(catalogue: const <GroceryProduct>[empty]),
    );
    await tester.pumpWidget(
      groceryRouterApp(const GroceryProductDetailScreen(productId: 'gp-empty'), container),
    );
    await tester.pump();

    expect(find.text('غير متوفر حاليًا'), findsOneWidget);
    expect(cta(tester).enabled, isFalse);
  });

  testWidgets('an unknown id shows the empty state', (WidgetTester tester) async {
    useTallScreen(tester, height: 2200);
    final container = groceryContainer();
    await tester.pumpWidget(
      groceryRouterApp(const GroceryProductDetailScreen(productId: 'missing'), container),
    );
    await tester.pump();

    expect(find.text('المنتج غير متوفر'), findsOneWidget);
  });

  testWidgets('a failing product read shows the error state', (WidgetTester tester) async {
    useTallScreen(tester, height: 2200);
    final container = groceryContainer(
      repository: FailingGroceryRepository(failProduct: true),
    );
    await tester.pumpWidget(
      groceryRouterApp(const GroceryProductDetailScreen(productId: tomatoId), container),
    );
    await tester.pump();

    expect(find.text('تعذّر تحميل المنتج.'), findsOneWidget);
  });
}
