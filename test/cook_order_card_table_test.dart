import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/l10n/app_localizations.dart';
import 'package:tawsellni/features/kitchens/data/demo_kitchen_repository.dart';
import 'package:tawsellni/features/kitchens/presentation/cook_orders_screen.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';

/// Her order card's line items, as a table.
///
/// The bug this pins: the card drew each line as a loose row, so the money
/// landed wherever its own length put it and two rows of the same order did not
/// line up. A list of numbers that cannot be compared down a column is not a
/// list of numbers, it is three sentences.
///
/// The card is the *dense* table: three columns and no header, because at 320
/// wide four columns leave fifty points for the dish name and a header repeated
/// above every order in the list is clutter. The detail sheet keeps the header
/// and the unit price.
void main() {
  Future<void> pump(WidgetTester tester, {double width = 390}) async {
    tester.view.physicalSize = Size(width, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          kitchenRepositoryProvider.overrideWithValue(DemoKitchenRepository()),
        ],
        child: const MaterialApp(
          locale: Locale('ar', 'EG'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: CookOrdersScreen(),
        ),
      ),
    );
    await tester.pump();
    for (int i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Finder totals() => find.byWidgetPredicate(
        (Widget w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('cook-order-card-line-total-'),
      );

  testWidgets('every line total ends on the same right edge', (WidgetTester tester) async {
    await pump(tester);
    final Finder found = totals();
    expect(found, findsWidgets);
    final double edge = tester.getRect(found.first).right;
    for (int i = 0; i < found.evaluate().length; i++) {
      expect(
        tester.getRect(found.at(i)).right,
        moreOrLessEquals(edge, epsilon: 0.5),
        reason: 'a column whose rows do not share an edge is not a column',
      );
    }
  });

  testWidgets('the dense table has no header row', (WidgetTester tester) async {
    await pump(tester);
    // The header is the sheet's job; on the card it would repeat above every
    // order in the list.
    expect(find.byKey(const ValueKey<String>('cook-order-card-column-item')), findsNothing);
    expect(find.byKey(const ValueKey<String>('cook-order-card-column-total')), findsNothing);
  });

  testWidgets('the card fits 320 wide without clipping', (WidgetTester tester) async {
    await pump(tester, width: 320);
    expect(tester.takeException(), isNull);
    expect(totals(), findsWidgets);
  });
}
