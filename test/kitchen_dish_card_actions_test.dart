import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tawsellni/core/l10n/app_localizations.dart';
import 'package:tawsellni/core/theme/app_colors.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/core/theme/theme_tokens.dart';
import 'package:tawsellni/features/kitchens/data/demo_kitchen_repository.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';
import 'package:tawsellni/features/kitchens/presentation/dish_page.dart';
import 'package:tawsellni/features/kitchens/presentation/dish_unit_sheet.dart';
import 'package:tawsellni/features/kitchens/presentation/kitchens_home_screen.dart';
import 'package:tawsellni/features/kitchens/presentation/widgets/kitchen_widgets.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';

/// The dish in the kitchen card: two targets, two jobs.
///
/// The owner asked for the control on the dish as it appears in the list, and for
/// a tap on the dish itself to open the dish page. Those two must not fight: the
/// card's own tap opens the kitchen, the dish's tap opens the dish, and the
/// control adds without opening anything.
///
/// The rules that outrank all of it:
///   * a dish the kitchen has finished keeps its place, its name and its price,
///     and loses only the control;
///   * a dish sold in several units is added by choosing the unit — never by a
///     guess — and a dish sold one way is added in a single tap with no sheet.
const List<LocalizationsDelegate<dynamic>> _delegates =
    <LocalizationsDelegate<dynamic>>[
  AppLocalizations.delegate,
  GlobalMaterialLocalizations.delegate,
  GlobalWidgetsLocalizations.delegate,
  GlobalCupertinoLocalizations.delegate,
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const Kitchen kitchen = Kitchen(
    id: 'k1',
    name: 'مطبخ الوعد',
    area: 'فيصل',
    description: 'اكل شعبي',
    deliveryFee: 15,
  );
  const KitchenDish molokhia = KitchenDish(
    id: 'd-molokhia',
    kitchenId: 'k1',
    name: 'ملوخية',
    price: 50,
    unit: 'كيلو',
  );
  const KitchenDish half = KitchenDish(
    id: 'd-half',
    kitchenId: 'k1',
    name: 'ملوخية',
    price: 30,
    unit: 'نص كيلو',
    parentId: 'd-molokhia',
  );
  const KitchenDish quarter = KitchenDish(
    id: 'd-quarter',
    kitchenId: 'k1',
    name: 'ملوخية',
    price: 18,
    unit: 'ربع',
    parentId: 'd-molokhia',
  );
  const KitchenDish fattah = KitchenDish(
    id: 'd-fattah',
    kitchenId: 'k1',
    name: 'فتة',
    price: 120,
    available: false,
  );

  Future<void> pumpCard(
    WidgetTester tester, {
    required List<KitchenDish> dishes,
    List<KitchenDish> menu = const <KitchenDish>[],
    required void Function(KitchenDish) onOpen,
    required void Function(KitchenDish) onAdd,
    required VoidCallback onKitchenTap,
    int Function(String)? dishQty,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    AppColors.applyTheme(AppColors.tokens);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light(),
          locale: const Locale('ar', 'EG'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: _delegates,
          home: Scaffold(
            body: Directionality(
              textDirection: TextDirection.rtl,
              child: ListView(
                children: <Widget>[
                  KitchenCard(
                    kitchen: kitchen,
                    dishes: dishes,
                    menu: menu,
                    onTap: onKitchenTap,
                    dishQty: dishQty,
                    onDishOpen: onOpen,
                    onDishAdd: onAdd,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('the control adds the dish without opening the kitchen',
      (WidgetTester tester) async {
    final List<String> added = <String>[];
    int kitchenTaps = 0;
    int opened = 0;
    await pumpCard(
      tester,
      dishes: const <KitchenDish>[molokhia],
      onOpen: (KitchenDish _) => opened++,
      onAdd: (KitchenDish dish) => added.add(dish.id),
      onKitchenTap: () => kitchenTaps++,
    );

    final Finder add = find.byKey(const ValueKey<String>('dish-add-d-molokhia'));
    expect(add, findsOneWidget, reason: 'the dish in the list has no add control');

    await tester.tap(add);
    await tester.pump();

    expect(added, <String>['d-molokhia']);
    expect(opened, 0, reason: 'adding must not also open the dish');
    expect(kitchenTaps, 0, reason: 'adding must not also open the kitchen');
  });

  testWidgets('tapping the dish opens the dish page, not the kitchen',
      (WidgetTester tester) async {
    final List<String> opened = <String>[];
    int kitchenTaps = 0;
    await pumpCard(
      tester,
      dishes: const <KitchenDish>[molokhia],
      onOpen: (KitchenDish dish) => opened.add(dish.id),
      onAdd: (KitchenDish _) {},
      onKitchenTap: () => kitchenTaps++,
    );

    await tester.tap(find.byKey(const ValueKey<String>('dish-open-d-molokhia')));
    await tester.pump();

    expect(opened, <String>['d-molokhia']);
    expect(kitchenTaps, 0, reason: 'the dish tap must not fall through to the card');
  });

  testWidgets('a sold-out dish keeps its place and loses only the control',
      (WidgetTester tester) async {
    final List<String> opened = <String>[];
    int kitchenTaps = 0;
    await pumpCard(
      tester,
      dishes: const <KitchenDish>[molokhia, fattah],
      onOpen: (KitchenDish dish) => opened.add(dish.id),
      onAdd: (KitchenDish _) {},
      onKitchenTap: () => kitchenTaps++,
    );

    expect(find.byKey(const ValueKey<String>('kitchen-dish-d-fattah')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('dish-add-d-fattah')), findsNothing);
    expect(find.byKey(const ValueKey<String>('dish-sold-out-d-fattah')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('dish-add-d-molokhia')), findsOneWidget);

    // A finished dish can still be looked at: only ordering is gone.
    await tester.tap(find.byKey(const ValueKey<String>('dish-open-d-fattah')));
    await tester.pump();
    expect(opened, <String>['d-fattah']);
    expect(kitchenTaps, 0);
  });

  testWidgets('a dish sold in three units says so and shows the lowest price',
      (WidgetTester tester) async {
    await pumpCard(
      tester,
      dishes: const <KitchenDish>[molokhia],
      menu: const <KitchenDish>[molokhia, half, quarter],
      onOpen: (KitchenDish _) {},
      onAdd: (KitchenDish _) {},
      onKitchenTap: () {},
    );

    expect(find.byKey(const ValueKey<String>('dish-units-d-molokhia')), findsOneWidget);
    final Text price = tester.widget<Text>(
      find.byKey(const ValueKey<String>('dish-price-d-molokhia')),
    );
    // 18.00 is the quarter's price, and «من» says it is not the whole dish.
    expect(price.data, contains('18.00'));
    expect(price.data, contains('من'));
  });

  testWidgets('the unit sheet asks which unit, and the one picked goes in',
      (WidgetTester tester) async {
    KitchenDish? chosen;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    AppColors.applyTheme(AppColors.tokens);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light(),
          locale: const Locale('ar', 'EG'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: _delegates,
          home: Builder(
            builder: (BuildContext context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () async {
                    chosen = await showDishUnitSheet(
                      context,
                      kitchen: kitchen,
                      dish: molokhia,
                      units: const <KitchenDish>[molokhia, half, quarter],
                    );
                  },
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('dish-unit-sheet')), findsOneWidget);
    // Every unit is offered with its own price.
    expect(find.text('كيلو'), findsWidgets);
    expect(find.text('نص كيلو'), findsOneWidget);
    expect(find.text('ربع'), findsOneWidget);
    expect(find.text('30.00 ج.م'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('dish-unit-choice-d-half')));
    await tester.pumpAndSettle();
    expect(chosen?.id, 'd-half');
  });

  testWidgets('the dish page lists the units, each with its own price and add',
      (WidgetTester tester) async {
    final List<String> added = <String>[];
    final List<int> quantities = <int>[];
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    AppColors.applyTheme(AppColors.tokens);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light(),
          locale: const Locale('ar', 'EG'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: _delegates,
          // The sheet gives the page a tight width; a bare Scaffold body does
          // not, and a Row with an Expanded inside loose constraints has no
          // width to divide.
          home: Scaffold(
            body: SizedBox(
              width: 390,
              child: DishPage(
                kitchen: kitchen,
                dish: molokhia,
                units: const <KitchenDish>[molokhia, half, quarter],
                onAdd: (KitchenDish unit, int qty) {
                  added.add(unit.id);
                  quantities.add(qty);
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    for (final KitchenDish unit in <KitchenDish>[molokhia, half, quarter]) {
      expect(find.byKey(ValueKey<String>('dish-unit-${unit.id}')), findsOneWidget);
      expect(find.byKey(ValueKey<String>('dish-unit-add-${unit.id}')), findsOneWidget);
    }
    expect(find.text('18.00 ج.م'), findsOneWidget);

    // The half-kilo row, two of them.
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey<String>('dish-unit-d-half')),
        matching: find.byKey(const ValueKey<String>('quantity-plus')),
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('dish-unit-add-d-half')));
    await tester.pump();

    expect(added, <String>['d-half']);
    expect(quantities, <int>[2]);
  });

  testWidgets('the control carries the count once the dish is in the cart',
      (WidgetTester tester) async {
    await pumpCard(
      tester,
      dishes: const <KitchenDish>[molokhia],
      onOpen: (KitchenDish _) {},
      onAdd: (KitchenDish _) {},
      onKitchenTap: () {},
      dishQty: (String dishId) => dishId == 'd-molokhia' ? 2 : 0,
    );

    expect(find.byKey(const ValueKey<String>('dish-add-d-molokhia')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('dish-qty-d-molokhia')), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
  });

  testWidgets('the price carries the brand colour, in every theme he ships',
      (WidgetTester tester) async {
    await pumpCard(
      tester,
      dishes: const <KitchenDish>[molokhia],
      onOpen: (KitchenDish _) {},
      onAdd: (KitchenDish _) {},
      onKitchenTap: () {},
    );

    final Text price = tester.widget<Text>(
      find.byKey(const ValueKey<String>('dish-price-d-molokhia')),
    );
    expect(price.style?.color, AppColors.primary,
        reason: 'the price should be the brand colour, not the grey a caption gets');
    expect(price.style?.fontWeight, isNot(FontWeight.w400),
        reason: 'the price should carry a weight above body text');

    for (final ThemeSpec spec in ThemeRegistry.all) {
      for (final ThemeTokens tokens in <ThemeTokens>[spec.light, spec.dark]) {
        expect(
          contrastRatio(tokens.primary, tokens.surface),
          greaterThanOrEqualTo(4.5),
          reason: '${spec.id} ${tokens.brightness.name}: the price would fade into the card',
        );
      }
    }
  });

  testWidgets('on the real list the control adds a one-unit dish with no sheet',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        kitchenRepositoryProvider.overrideWithValue(DemoKitchenRepository()),
      ],
    );
    addTearDown(container.dispose);
    AppColors.applyTheme(AppColors.tokens);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          locale: const Locale('ar', 'EG'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: _delegates,
          home: const KitchensHomeScreen(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // ملوخية is the demo's dish with three units: the control asks which one.
    await tester.tap(find.byKey(const ValueKey<String>('dish-add-dish-molokhia')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('dish-unit-sheet')), findsOneWidget,
        reason: 'a dish with units must ask before it adds');
    expect(container.read(kitchenCartProvider).itemCount, 0);

    await tester.tap(find.byKey(const ValueKey<String>('dish-unit-choice-dish-molokhia-half')));
    await tester.pumpAndSettle();
    expect(container.read(kitchenCartProvider).qtyOf('dish-molokhia-half'), 1,
        reason: 'the unit chosen is the one that goes in');
    expect(container.read(kitchenCartProvider).qtyOf('dish-molokhia'), 0,
        reason: 'nothing is added to the head dish by guesswork');
  });

  testWidgets('on the real list a one-unit dish is added with a single tap',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        kitchenRepositoryProvider.overrideWithValue(DemoKitchenRepository()),
      ],
    );
    addTearDown(container.dispose);
    AppColors.applyTheme(AppColors.tokens);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          locale: const Locale('ar', 'EG'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: _delegates,
          home: const KitchensHomeScreen(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // محشي ورق عنب has no units: one tap, no sheet, one in the cart.
    await tester.tap(find.byKey(const ValueKey<String>('dish-add-dish-mahshi')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('dish-unit-sheet')), findsNothing,
        reason: 'a dish sold one way must not ask a question');
    expect(container.read(kitchenCartProvider).qtyOf('dish-mahshi'), 1);
  });
}
