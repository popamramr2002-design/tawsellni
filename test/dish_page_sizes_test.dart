import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/l10n/app_localizations.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';
import 'package:tawsellni/features/kitchens/presentation/dish_page.dart';
import 'package:tawsellni/features/kitchens/presentation/widgets/kitchen_order_lines.dart';

/// The dish page with sizes and extras (20270215).
///
/// What has to hold: choosing a size changes the price on the button before she
/// presses it, ticking an extra adds its price once, and both are handed to the
/// cart with the quantity — a chip that changes nothing on the button is a
/// control that lies.
void main() {
  const Kitchen kitchen = Kitchen(id: 'k1', name: 'مطبخ الوعد', area: 'فيصل');
  const KitchenDish dish = KitchenDish(
    id: 'd1',
    kitchenId: 'k1',
    name: 'ملوخية',
    price: 95,
    unit: 'كيلو',
  );
  const DishSize plate = DishSize(id: 's1', name: 'طبق', unit: 'طبق', price: 60);
  const DishSize kilo = DishSize(id: 's2', name: 'كيلو', unit: 'كيلو', price: 95);
  const DishAddon pickles = DishAddon(id: 'a1', name: 'مخلل', price: 10);

  Future<void> pump(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light(),
          locale: const Locale('ar', 'EG'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(body: child),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('the size she picks is the price on the button', (WidgetTester tester) async {
    int qty = 0;
    DishSize? chosen;
    List<DishAddon> addons = const <DishAddon>[];
    await pump(
      tester,
      DishPage(
        kitchen: kitchen,
        dish: dish,
        extras: const DishExtras(sizes: <DishSize>[plate, kilo], addons: <DishAddon>[pickles]),
        onAdd: (int q, DishSize? size, List<DishAddon> a) {
          qty = q;
          chosen = size;
          addons = a;
        },
      ),
    );

    // The first size is the default, so the price shown is a real price.
    expect(find.textContaining('60'), findsWidgets);

    await tester.tap(find.byKey(const ValueKey<String>('dish-size-s2')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('dish-addon-a1')));
    await tester.pump();

    // 95 (the kilo) + 10 (the pickles), once.
    expect(find.textContaining('105'), findsWidgets);

    await tester.tap(find.byKey(const ValueKey<String>('dish-page-add')));
    await tester.pump();

    expect(qty, 1);
    expect(chosen?.id, 's2');
    expect(addons.single.id, 'a1');
  });

  testWidgets('the receipt prints the size and prices the extras', (WidgetTester tester) async {
    await pump(
      tester,
      const KitchenOrderLines(
        items: <KitchenOrderItem>[
          KitchenOrderItem(
            dishId: 'd1',
            name: 'ملوخية',
            qty: 2,
            unitPrice: 60,
            unit: 'كيلو',
            sizeId: 's1',
            sizeName: 'طبق',
            addons: <KitchenOrderAddon>[
              KitchenOrderAddon(id: 'a1', name: 'مخلل', price: 10),
            ],
          ),
        ],
      ),
    );

    // The dish cell carries the size, and the unit printed is the size's — not
    // «كيلو» under a plate.
    expect(find.text('ملوخية — طبق'), findsOneWidget);
    expect(find.textContaining('مخلل'), findsOneWidget);
    // 2 × 60 + 10 once.
    expect(find.textContaining('130'), findsWidgets);
  });

  testWidgets('a dish with no sizes has no size row at all', (WidgetTester tester) async {
    await pump(
      tester,
      DishPage(
        kitchen: kitchen,
        dish: dish,
        onAdd: (int q, DishSize? s, List<DishAddon> a) {},
      ),
    );
    expect(find.byKey(const ValueKey<String>('dish-size-s1')), findsNothing);
    expect(find.textContaining('95'), findsWidgets);
  });
}