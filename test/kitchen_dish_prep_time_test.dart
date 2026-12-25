import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/l10n/app_localizations.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';
import 'package:tawsellni/features/kitchens/presentation/widgets/kitchen_widgets.dart';

/// The dish's prep time: the promise she makes, what the customer reads, and the
/// bound the column enforces.
///
/// The order estimate is the longest of these (migration 20270174), so a wrong
/// number here is a wrong promise on someone's dinner, and an untimed dish is
/// skipped rather than guessed — which is only honest if she is told.
void main() {
  KitchenDish dish({int? prepMinutes}) => KitchenDish(
        id: 'd1',
        kitchenId: 'k1',
        name: 'محشي',
        price: 45,
        available: true,
        prepMinutes: prepMinutes,
      );

  // The unit is fixed here because this file is about the prep time: a draft
  // that is also missing its unit would answer `missing_unit` first and the
  // bound under test would never be reached (20270211).
  KitchenDishDraft draft({int? prepMinutes}) => KitchenDishDraft(
        kitchenId: 'k1',
        name: 'محشي',
        price: 45,
        prepMinutes: prepMinutes,
        unit: 'كيلو',
        section: 'أكل بيتي جاهز',
      );

  Future<void> pump(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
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
    );
    await tester.pump();
  }

  test('the form refuses what the column would refuse', () {
    // The same 1-240 bound as kitchen_dishes_prep_minutes_check, refused with a
    // sentence instead of a failed insert.
    expect(draft(prepMinutes: 0).firstProblem, 'invalid_prep_minutes');
    expect(draft(prepMinutes: 241).firstProblem, 'invalid_prep_minutes');
    expect(draft(prepMinutes: 1).firstProblem, isNull);
    expect(draft(prepMinutes: 240).firstProblem, isNull);
    // Untimed is allowed: the order maths skips it.
    expect(draft().firstProblem, isNull);
  });

  test('the draft carries the time into the row', () {
    expect(draft(prepMinutes: 30).toMap()['prep_minutes'], 30);
    expect(draft().toMap()['prep_minutes'], isNull);
  });

  testWidgets('the customer reads the time on the dish', (WidgetTester tester) async {
    await pump(
      tester,
      DishTile(
        dish: dish(prepMinutes: 30),
        qty: 0,
        onOpen: () {},
        onAdd: () {},
        onIncrement: () {},
        onDecrement: () {},
      ),
    );

    expect(
      tester.widget<Text>(find.byKey(const ValueKey<String>('dish-prep-d1'))).data,
      '30 دقيقة',
    );
  });

  testWidgets('an untimed dish says nothing rather than guessing',
      (WidgetTester tester) async {
    await pump(
      tester,
      DishTile(
        dish: dish(),
        qty: 0,
        onOpen: () {},
        onAdd: () {},
        onIncrement: () {},
        onDecrement: () {},
      ),
    );

    expect(find.byKey(const ValueKey<String>('dish-prep-d1')), findsNothing);
  });
}
