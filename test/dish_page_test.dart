import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/l10n/app_localizations.dart';
import 'package:tawsellni/core/router/routes.dart';
import 'package:tawsellni/core/theme/app_colors.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';
import 'package:tawsellni/features/kitchens/presentation/dish_page.dart';
import 'package:tawsellni/features/kitchens/presentation/widgets/kitchen_widgets.dart';

/// The dish page: what she is buying, what it costs, and one control that says
/// both.
void main() {
  const Kitchen kitchen = Kitchen(
    id: 'k1',
    name: 'مطبخ الوعد',
    area: 'الجيزة',
    deliveryFee: 15,
  );
  const KitchenDish dish = KitchenDish(
    id: 'd1',
    kitchenId: 'k1',
    name: 'محشي ورق عنب',
    description: 'يكفي شخصين',
    price: 95,
  );

  Future<void> pump(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    AppColors.applyTheme(AppColors.tokens);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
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

  testWidgets('the dish page shows the dish and the total is in the button',
      (WidgetTester tester) async {
    int added = 0;
    await pump(
      tester,
      DishPage(kitchen: kitchen, dish: dish, onAdd: (int qty, DishSize? size, List<DishAddon> addons) => added += qty),
    );

    expect(find.text('محشي ورق عنب'), findsOneWidget);
    // No photo on this dish, so there is no empty band above the name: the sheet
    // starts with the dish itself.
    expect(find.byType(KitchenImage), findsNothing);
    expect(find.text('يكفي شخصين'), findsOneWidget);
    expect(find.text('مطبخ الوعد'), findsOneWidget);
    final String money = kitchenMoney(95);
    expect(find.text(money), findsOneWidget);

    // The running total is inside the button, so the price of the press is on
    // the thing being pressed.
    expect(find.textContaining(money), findsWidgets);

    await tester.tap(find.byKey(const ValueKey<String>('dish-page-add')));
    expect(added, 1);
  });

  testWidgets('a sold out dish opens, and has no way to order',
      (WidgetTester tester) async {
    int added = 0;
    await pump(
      tester,
      const DishPage(
        kitchen: kitchen,
        dish: KitchenDish(
          id: 'd2',
          kitchenId: 'k1',
          name: 'كفتة',
          price: 120,
          available: false,
        ),
        onAdd: _noop,
      ),
    );
    expect(added, 0);

    // Still readable: photo slot, name, price.
    expect(find.text('كفتة'), findsOneWidget);
    // Ordering is gone, and the bar says why in her own words, not the words
    // reserved for «we do not deliver to your area».
    expect(find.byKey(const ValueKey<String>('dish-page-add')), findsNothing);
    expect(find.byKey(const ValueKey<String>('dish-page-unavailable-bar')), findsOneWidget);
    expect(find.text('خلص دلوقتي'), findsWidgets);
  });

  test('a dish has its own address', () {
    expect(AppRoutes.kitchenDish('k1', 'd1'), '/kitchens/k/k1/dish/d1');
    expect(AppRoutes.kitchenDishPattern, '/kitchens/k/:id/dish/:dishId');
  });
}

void _noop(int _, DishSize? __, List<DishAddon> ___) {}
