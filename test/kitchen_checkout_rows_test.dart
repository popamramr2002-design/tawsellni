import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/l10n/app_localizations.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';
import 'package:tawsellni/features/kitchens/presentation/kitchen_checkout_screen.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';

/// The checkout's rows and its totals block, checked against each other.
///
/// The rows are the editor and the receipt's four-column table is read-only, so
/// they are allowed to look different. What they are not allowed to do is
/// disagree about a number: a receipt and an editor that differ by a piastre is
/// the kind of thing nobody notices until a customer does.
double moneyOf(WidgetTester tester, String key) {
  final String text =
      tester.widget<Text>(find.byKey(ValueKey<String>(key))).data!;
  final RegExpMatch? match = RegExp(r'[0-9][0-9,]*(?:\.[0-9]+)?').firstMatch(text);
  expect(match, isNotNull, reason: 'no number in "$text"');
  return double.parse(match!.group(0)!.replaceAll(',', ''));
}

KitchenDish dish(String id, String name, double price) => KitchenDish(
      id: id,
      kitchenId: 'kitchen-umm-salma',
      name: name,
      price: price,
    );

Future<ProviderContainer> pump(WidgetTester tester) async {
  tester.view.physicalSize = const Size(390, 2000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final ProviderContainer container = ProviderContainer();
  addTearDown(container.dispose);
  container.read(kitchenCartProvider.notifier)
    ..add(dish('dish-mahshi', 'محشي ورق عنب', 95), qty: 2, kitchenName: 'مطبخ أم سلمى')
    ..add(dish('dish-kaware', 'كوارع', 110));

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        locale: const Locale('ar', 'EG'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: const KitchenCheckoutScreen(),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
  return container;
}

void main() {
  testWidgets('the rows add up to the totals block, exactly', (WidgetTester tester) async {
    await pump(tester);

    final double mahshi = moneyOf(tester, 'kitchen-checkout-line-total-dish-mahshi');
    final double kaware = moneyOf(tester, 'kitchen-checkout-line-total-dish-kaware');
    final double subtotal = moneyOf(tester, 'kitchen-checkout-subtotal');

    // 2 × 95 and 1 × 110, and the block agrees with the sum of the rows.
    expect(mahshi, 190);
    expect(kaware, 110);
    expect(mahshi + kaware, subtotal);

    // And the total is the sum of the three lines the block prints — food,
    // service, delivery. Three, not two: the model is food + service + delivery,
    // and a block that skipped the service line left the customer unable to
    // check the number he was paying.
    final double delivery = moneyOf(tester, 'kitchen-checkout-delivery');
    final double service = moneyOf(tester, 'kitchen-checkout-service');
    final double total = moneyOf(tester, 'kitchen-checkout-total');
    expect(find.byKey(const ValueKey<String>('kitchen-checkout-service')), findsOneWidget);
    expect(total, subtotal + delivery + service);
  });

  testWidgets('each row carries the name, the unit price and the quantity',
      (WidgetTester tester) async {
    await pump(tester);

    expect(
      tester.widget<Text>(find.byKey(const ValueKey<String>('kitchen-checkout-name-dish-mahshi'))).data,
      'محشي ورق عنب',
    );
    // The unit price is its own number and its own style: it is what he is not
    // buying, and it must not compete with the line total.
    expect(moneyOf(tester, 'kitchen-checkout-unit-dish-mahshi'), 95);
    expect(moneyOf(tester, 'kitchen-checkout-line-total-dish-mahshi'), 190);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey<String>('kitchen-checkout-qty-dish-mahshi'))).data,
      '2',
    );
    // A thumbnail per row, even when the cook has no photo: the placeholder is
    // the image widget's own, so a dish without a picture does not collapse the
    // row's height.
    expect(find.byKey(const ValueKey<String>('kitchen-checkout-thumb-dish-mahshi')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('kitchen-checkout-thumb-dish-kaware')), findsOneWidget);
  });

  testWidgets('the stepper moves the row, the subtotal and the total together',
      (WidgetTester tester) async {
    await pump(tester);

    await tester.tap(find.byKey(const ValueKey<String>('kitchen-checkout-plus-dish-mahshi')));
    await tester.pump();

    expect(moneyOf(tester, 'kitchen-checkout-line-total-dish-mahshi'), 285);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey<String>('kitchen-checkout-qty-dish-mahshi'))).data,
      '3',
    );
    expect(moneyOf(tester, 'kitchen-checkout-subtotal'), 285 + 110);

    await tester.tap(find.byKey(const ValueKey<String>('kitchen-checkout-minus-dish-mahshi')));
    await tester.pump();
    expect(moneyOf(tester, 'kitchen-checkout-line-total-dish-mahshi'), 190);
    expect(moneyOf(tester, 'kitchen-checkout-subtotal'), 190 + 110);
  });

  testWidgets('the fee is on screen before the button, not behind a tap',
      (WidgetTester tester) async {
    await pump(tester);

    // The selling point against the competitor: a known delivery fee, printed,
    // with the total already including it. Nothing to press to find out.
    expect(find.byKey(const ValueKey<String>('kitchen-checkout-delivery')), findsOneWidget);
    expect(find.text('الإجمالي التقديري'), findsOneWidget);
    // The caveat is a caption under the figure, not a second clause of the label.
    expect(find.text('شامل التوصيل'), findsOneWidget);
  });

  testWidgets('each fee explains itself where it is printed',
      (WidgetTester tester) async {
    await pump(tester);

    expect(find.byKey(const ValueKey<String>('kitchen-checkout-delivery-info')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('kitchen-checkout-delivery-info')));
    await tester.pumpAndSettle();
    expect(
      find.text('أجرة التوصيل بتتحسب على حسب المسافة من المطبخ لعنوانك، وبتظهر هنا قبل الدفع.'),
      findsOneWidget,
    );
  });

  testWidgets('the note has a counter that starts at zero', (WidgetTester tester) async {
    await pump(tester);

    expect(
      tester.widget<Text>(find.byKey(const ValueKey<String>('kitchen-notes-counter'))).data,
      '0/500',
    );
  });
  testWidgets('there is no cash on this screen', (WidgetTester tester) async {
    await pump(tester);

    // The negative that holds the rule: the product takes payment in the app
    // only, so an offer of cash at the door must not exist here at all.
    expect(find.text('كاش عند التسليم'), findsNothing);
    // No chip to choose a payment method, because there is no choice of method:
    // the sentence below the wallet row is the only place the word «كاش» appears,
    // and it appears to say there is none. The chips that do exist are the
    // prepaid percentage (20270204), which is a different question.
    expect(find.byKey(const ValueKey<String>('kitchen-payment-cash')), findsNothing);
    // The three prepaid-percentage chips are gone (20270218): what is paid now
    // is the deposit, printed as two numbers above the button rather than asked
    // for as a choice. No chip here is a payment method, which is the rule this
    // test has always held.
    expect(find.byType(ChoiceChip), findsNothing);
    // The deposit is a provider read, so it lands one frame after the screen.
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('kitchen-deposit-line')),
      findsOneWidget,
      reason: 'the deposit is shown before he commits, not after',
    );
    expect(find.byKey(const ValueKey<String>('kitchen-payment-wallet')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey<String>('kitchen-payment-no-cash'))).data,
      'الدفع بيتم في التطبيق قبل الطلب — مفيش كاش عند التسليم.',
    );
  });
}
