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
import 'package:tawsellni/features/kitchens/data/demo_kitchen_repository.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';
import 'package:tawsellni/features/kitchens/presentation/kitchens_home_screen.dart';
import 'package:tawsellni/features/kitchens/presentation/widgets/kitchen_widgets.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';

/// The dish in the kitchen card: two targets, two jobs.
///
/// The owner asked for the control on the dish as it appears in the list, and for
/// a tap on the dish itself to open the dish page. Those two must not fight: the
/// card's own tap opens the kitchen, the dish's tap opens the dish, and the
/// control adds without opening anything. The rule that outranks all of it: a
/// dish the kitchen has finished keeps its place in the list and loses only the
/// control.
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
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: Directionality(
              textDirection: TextDirection.rtl,
              child: ListView(
                children: <Widget>[
                  KitchenCard(
                    kitchen: kitchen,
                    dishes: dishes,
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

    final Finder add =
        find.byKey(const ValueKey<String>('dish-add-d-molokhia'));
    expect(add, findsOneWidget,
        reason: 'the dish in the list has no add control');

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

    await tester
        .tap(find.byKey(const ValueKey<String>('dish-open-d-molokhia')));
    await tester.pump();

    expect(opened, <String>['d-molokhia']);
    expect(kitchenTaps, 0,
        reason: 'the dish tap must not fall through to the card');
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

    // Still in the list, still priced.
    expect(find.byKey(const ValueKey<String>('kitchen-dish-d-fattah')),
        findsOneWidget);
    expect(find.text('120.00 ج.م'), findsWidgets);
    // No control, and the reason is on the dish.
    expect(
        find.byKey(const ValueKey<String>('dish-add-d-fattah')), findsNothing);
    expect(find.byKey(const ValueKey<String>('dish-sold-out-d-fattah')),
        findsOneWidget);
    // The dish beside it keeps its control.
    expect(find.byKey(const ValueKey<String>('dish-add-d-molokhia')),
        findsOneWidget);

    // A finished dish can still be looked at: only ordering is gone.
    await tester.tap(find.byKey(const ValueKey<String>('dish-open-d-fattah')));
    await tester.pump();
    expect(opened, <String>['d-fattah']);
    expect(kitchenTaps, 0);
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

    expect(find.byKey(const ValueKey<String>('dish-add-d-molokhia')),
        findsOneWidget);
    expect(find.byKey(const ValueKey<String>('dish-qty-d-molokhia')),
        findsOneWidget);
    expect(find.text('2'), findsOneWidget);
  });

  testWidgets('on the real list the control fills the cart and the dish opens',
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
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: const KitchensHomeScreen(),
        ),
      ),
    );
    // The list, then the strip's previews: two reads, one after the other.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final Finder add =
        find.byKey(const ValueKey<String>('dish-add-dish-mahshi'));
    expect(add, findsOneWidget,
        reason: 'the demo kitchen strip has no add control');

    await tester.tap(add);
    await tester.pump();
    expect(container.read(kitchenCartProvider).qtyOf('dish-mahshi'), 1);
    expect(find.byKey(const ValueKey<String>('dish-page-add')), findsNothing,
        reason: 'adding must not open the dish page');

    await tester
        .tap(find.byKey(const ValueKey<String>('dish-open-dish-mahshi')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey<String>('dish-page-add')), findsOneWidget,
        reason: 'tapping the dish should open its page');
  });
}
