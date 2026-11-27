import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/features/grocery/data/demo_grocery_repository.dart';
import 'package:tawsellni/features/grocery/domain/entities/product_model.dart';
import 'package:tawsellni/features/grocery/presentation/grocery_home_screen.dart';
import 'package:tawsellni/features/grocery/providers/grocery_providers.dart';

import 'support/grocery_harness.dart';

/// Counts `search` calls, to prove the 300 ms debounce collapses keystrokes.
class CountingRepository extends DemoGroceryRepository {
  int searchCalls = 0;

  @override
  Future<List<GroceryProduct>> search(String query) {
    searchCalls += 1;
    return super.search(query);
  }
}

void main() {
  testWidgets('renders the title, search field and catalogue', (WidgetTester tester) async {
    useTallScreen(tester);
    final container = groceryContainer();
    await tester.pumpWidget(groceryRouterApp(const GroceryHomeScreen(), container));
    await tester.pump();

    expect(find.text('طازة — سوبر ماركت'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('grocery-search')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('grocery-product-$tomatoId')), findsOneWidget);
    expect(find.text('طماطم بلدي'), findsOneWidget);
  });

  testWidgets('shows every aisle as a chip plus "الكل"', (WidgetTester tester) async {
    useTallScreen(tester);
    final container = groceryContainer();
    await tester.pumpWidget(groceryRouterApp(const GroceryHomeScreen(), container));
    await tester.pump();

    expect(find.byKey(const ValueKey<String>('grocery-category-all')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('grocery-category-gc-fresh')), findsOneWidget);
    // The chip row scrolls: the data, not the off-screen widgets, is what proves
    // all six aisles are wired.
    final List<GroceryCategory>? categories =
        container.read(groceryCategoriesProvider).value;
    expect(categories, isNotNull);
    expect(
      categories!.map((GroceryCategory c) => c.id),
      containsAll(<String>[
        'gc-fresh',
        'gc-dairy',
        'gc-bakery',
        'gc-drinks',
        'gc-cleaning',
        'gc-pantry',
      ]),
    );
  });

  testWidgets('picking an aisle narrows the grid to that category', (WidgetTester tester) async {
    useTallScreen(tester);
    final container = groceryContainer();
    await tester.pumpWidget(groceryRouterApp(const GroceryHomeScreen(), container));
    await tester.pump();

    await tester.ensureVisible(find.byKey(const ValueKey<String>('grocery-category-gc-dairy')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('grocery-category-gc-dairy')));
    await tester.pump();
    await tester.pump();
    await tester.pump();

    expect(find.text('لبن طازج'), findsOneWidget);
    expect(find.text('طماطم بلدي'), findsNothing);
  });

  testWidgets('typing filters the catalogue through the search provider',
      (WidgetTester tester) async {
    useTallScreen(tester);
    final container = groceryContainer();
    await tester.pumpWidget(groceryRouterApp(const GroceryHomeScreen(), container));
    await tester.pump();

    await tester.enterText(find.byKey(const ValueKey<String>('grocery-search')), 'لبن');
    await tester.pump();
    await tester.pump();

    expect(find.text('لبن طازج'), findsOneWidget);
    expect(find.text('طماطم بلدي'), findsNothing);
  });

  testWidgets('debounce collapses three keystrokes into one search',
      (WidgetTester tester) async {
    useTallScreen(tester);
    final CountingRepository repository = CountingRepository();
    final container = groceryContainer(
      repository: repository,
      debounce: const Duration(milliseconds: 300),
    );
    await tester.pumpWidget(groceryRouterApp(const GroceryHomeScreen(), container));
    await tester.pump();

    for (final String query in <String>['ط', 'طم', 'طما']) {
      await tester.enterText(find.byKey(const ValueKey<String>('grocery-search')), query);
      await tester.pump(const Duration(milliseconds: 10));
    }
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();

    expect(repository.searchCalls, 1);
  });

  testWidgets('adding a product fills the cart badge', (WidgetTester tester) async {
    useTallScreen(tester);
    final container = groceryContainer();
    await tester.pumpWidget(groceryRouterApp(const GroceryHomeScreen(), container));
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey<String>('grocery-add-$tomatoId')));
    await tester.pump();

    expect(container.read(groceryCartProvider).itemCount, 1);
    expect(find.byKey(const ValueKey<String>('grocery-cart-badge')), findsOneWidget);
    expect(find.text('أُضيف طماطم بلدي للسلة'), findsOneWidget);
  });

  testWidgets('a kept query is shown in the field and still filters the grid',
      (WidgetTester tester) async {
    useTallScreen(tester);
    final container = groceryContainer();
    container.read(groceryQueryProvider.notifier).state = 'لبن';
    await tester.pumpWidget(groceryRouterApp(const GroceryHomeScreen(), container));
    await tester.pump();

    final TextFormField field =
        tester.widget<TextFormField>(find.byKey(const ValueKey<String>('grocery-search')));
    expect(field.controller?.text, 'لبن');
    expect(find.text('لبن طازج'), findsOneWidget);
    expect(find.text('طماطم بلدي'), findsNothing);
  });

  testWidgets('the selected aisle also narrows search results', (WidgetTester tester) async {
    useTallScreen(tester);
    final container = groceryContainer();
    await tester.pumpWidget(groceryRouterApp(const GroceryHomeScreen(), container));
    await tester.pump();

    await tester.ensureVisible(find.byKey(const ValueKey<String>('grocery-category-gc-fresh')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('grocery-category-gc-fresh')));
    await tester.pump();

    await tester.enterText(find.byKey(const ValueKey<String>('grocery-search')), 'لبن');
    await tester.pump();
    await tester.pump();

    expect(find.text('لبن طازج'), findsNothing);
    expect(find.text('لا نتائج للبحث'), findsOneWidget);
  });

  testWidgets('an empty aisle shows the empty state', (WidgetTester tester) async {
    useTallScreen(tester);
    final container = groceryContainer(
      repository: FixedGroceryRepository(catalogue: const <GroceryProduct>[]),
    );
    await tester.pumpWidget(groceryRouterApp(const GroceryHomeScreen(), container));
    await tester.pump();

    expect(find.text('لا منتجات في هذا القسم'), findsOneWidget);
    expect(find.text('جرّب قسمًا آخر، أو عُد لاحقًا بعد تحديث المتجر.'), findsOneWidget);
  });

  testWidgets('a failing catalogue shows the error state and offers a retry',
      (WidgetTester tester) async {
    useTallScreen(tester);
    final container = groceryContainer(
      repository: FailingGroceryRepository(failProducts: true),
    );
    await tester.pumpWidget(groceryRouterApp(const GroceryHomeScreen(), container));
    await tester.pump();

    expect(find.text('تعذّر تحميل المنتجات.'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('retry-button')), findsOneWidget);
  });

  testWidgets('tapping a card opens the product route', (WidgetTester tester) async {
    useTallScreen(tester);
    final container = groceryContainer();
    await tester.pumpWidget(groceryRouterApp(const GroceryHomeScreen(), container));
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey<String>('grocery-product-$tomatoId')));
    await tester.pumpAndSettle();

    expect(find.text('product-marker-$tomatoId'), findsOneWidget);
  });

  testWidgets('the app-bar cart button opens /cart', (WidgetTester tester) async {
    useTallScreen(tester);
    final container = groceryContainer();
    await tester.pumpWidget(groceryRouterApp(const GroceryHomeScreen(), container));
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey<String>('grocery-cart-button')));
    await tester.pumpAndSettle();

    expect(find.text('cart-marker'), findsOneWidget);
  });
}
