import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/l10n/app_localizations.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';
import 'package:tawsellni/features/kitchens/presentation/widgets/kitchen_widgets.dart';

/// The open half of the clock: «مفتوح لحد 11:00 م».
///
/// The closed half already had a sentence. An open kitchen said nothing at all,
/// so a customer could not tell whether he had twenty minutes or three hours —
/// which is the question he is actually asking when he starts choosing food.
void main() {
  Kitchen kitchen({
    bool isOpen = true,
    bool? isOpenNow,
    DateTime? opensNextAt,
    DateTime? closesNextAt,
  }) =>
      Kitchen(
        id: 'k1',
        name: 'مطبخ أم سلمى',
        area: 'فيصل',
        city: 'الجيزة',
        description: 'أكل بيتي',
        isOpen: isOpen,
        isOpenNow: isOpenNow,
        opensNextAt: opensNextAt,
        closesNextAt: closesNextAt,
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

  test('the closing time is the same format the rest of the app prints', () {
    // Latin digits, twelve-hour clock, and the Arabic meridiem — the exact shape
    // «يفتح بكرة 6:00 م» already uses, so the two halves of the sentence match.
    expect(kitchenClosingTime(DateTime(2026, 12, 24, 23, 0)), '11:00 م');
    expect(kitchenClosingTime(DateTime(2026, 12, 25, 2, 0)), '2:00 ص');
    expect(kitchenClosingTime(DateTime(2026, 12, 25, 12, 0)), '12:00 م');
  });

  testWidgets('an open kitchen with a closing time says when it shuts',
      (WidgetTester tester) async {
    await pump(
      tester,
      KitchenCard(
        kitchen: kitchen(
          isOpenNow: true,
          closesNextAt: DateTime(2026, 12, 24, 23, 0),
        ),
        onTap: () {},
      ),
    );

    expect(
      tester.widget<Text>(find.byKey(const ValueKey<String>('kitchen-until-k1'))).data,
      'مفتوح لحد 11:00 م',
    );
    // Open means no closed badge over the photo.
    expect(find.byKey(const ValueKey<String>('kitchen-card-closed-k1')), findsNothing);
  });

  testWidgets('a closed kitchen says when it opens and never when it shuts',
      (WidgetTester tester) async {
    await pump(
      tester,
      KitchenCard(
        kitchen: kitchen(
          isOpenNow: false,
          opensNextAt: DateTime(2026, 12, 25, 18, 0),
        ),
        onTap: () {},
      ),
    );

    expect(find.byKey(const ValueKey<String>('kitchen-until-k1')), findsNothing);
    final Text badge = tester
        .widget<Text>(find.byKey(const ValueKey<String>('kitchen-card-closed-k1')));
    expect(badge.data, startsWith('مقفول دلوقتي — يفتح'));
  });

  testWidgets('no clock column means no closing time on the card',
      (WidgetTester tester) async {
    await pump(tester, KitchenCard(kitchen: kitchen(), onTap: () {}));
    expect(find.byKey(const ValueKey<String>('kitchen-until-k1')), findsNothing);
  });

  testWidgets('the order door says why the plus is dead, and when it revives',
      (WidgetTester tester) async {
    await pump(
      tester,
      KitchenClosedDoorNote(
        kitchen: kitchen(isOpenNow: false, opensNextAt: DateTime(2026, 12, 25, 18, 0)),
      ),
    );

    final Text title = tester.widget<Text>(
      find.byKey(const ValueKey<String>('kitchen-door-closed-title')),
    );
    // The opening label already says «يفتح بكرة 6:00 م», so the template must not
    // say it again: the first render read «مقفول دلوقتي — يفتح يفتح بكرة 6:00 م»
    // and the doubling was invisible at 1× and obvious at 3×.
    expect(title.data, startsWith('مقفول دلوقتي — '));
    expect('يفتح'.allMatches(title.data!).length, 1,
        reason: 'the word appears exactly once: ${title.data}');
    expect(
      tester.widget<Text>(find.byKey(const ValueKey<String>('kitchen-door-closed-body'))).data,
      'الأكل معروض، والطلب لما يفتح.',
    );
  });

  testWidgets('a door shut with no week behind it claims no opening time',
      (WidgetTester tester) async {
    await pump(tester, KitchenClosedDoorNote(kitchen: kitchen(isOpenNow: false)));
    expect(
      tester.widget<Text>(find.byKey(const ValueKey<String>('kitchen-door-closed-title'))).data,
      'المطبخ مقفول دلوقتي',
    );
  });
}
