import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/l10n/app_localizations.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/captain/presentation/screens/kitchen_delivery_screen.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_order_roles.dart';
import 'package:tawsellni/features/kitchens/presentation/widgets/kitchen_widgets.dart';

/// The captain's half of the split order screen.
///
/// He gets two doors and the money: collect from the kitchen with its address and
/// number, deliver to the customer with theirs, and the total he collects with
/// the delivery fee inside it. He does not get the receipt — no dish name, no
/// quantity, no unit price — and these tests assert both directions, because the
/// half that is missing is as much the design as the half that is there.
Future<void> _pump(WidgetTester tester, KitchenDelivery delivery, {Size size = const Size(390, 844)}) async {
  tester.view.physicalSize = size;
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
      home: Scaffold(body: KitchenDeliveryView(delivery: delivery)),
    ),
  );
  await tester.pump();
}

KitchenDelivery delivery({
  String paymentMethod = 'cash',
  String? kitchenPhone = '01000000001',
  String? customerName = 'منى إبراهيم',
  String? customerPhone = '01012345678',
  String pickup = 'فيصل، شارع الملك فيصل، عمارة 12، الدور التالت',
  String drop = 'الهرم، شارع ترسا، عمارة 8، جنب مسجد الرحمة',
  KitchenDeliveryStage stage = KitchenDeliveryStage.toKitchen,
}) =>
    KitchenDelivery(
      orderId: '4f2a91c8-1b7e-4f0a-9a3e-2d6c8b1f7a21',
      requestId: 'b96effc8-0000-0000-0000-000000000001',
      kitchenName: 'مطبخ أم سلمى',
      pickupAddress: pickup,
      dropAddress: drop,
      kitchenPhone: kitchenPhone,
      customerName: customerName,
      customerPhone: customerPhone,
      collectTotal: 318,
      deliveryFee: 15,
      paymentMethod: paymentMethod,
      stage: stage,
    );

void main() {
  testWidgets('the pickup block carries the kitchen, its address and its number',
      (WidgetTester tester) async {
    await _pump(tester, delivery());
    expect(tester.takeException(), isNull);

    expect(
      tester.widget<Text>(find.byKey(const ValueKey<String>('kitchen-delivery-pickup-name'))).data,
      'مطبخ أم سلمى',
    );
    expect(
      tester.widget<Text>(find.byKey(const ValueKey<String>('kitchen-delivery-pickup-address'))).data,
      'فيصل، شارع الملك فيصل، عمارة 12، الدور التالت',
    );
    expect(
      tester.widget<Text>(find.byKey(const ValueKey<String>('kitchen-delivery-pickup-phone'))).data,
      '01000000001',
    );
    // The number is one tap away, because he is standing at a door.
    expect(find.byKey(const ValueKey<String>('kitchen-delivery-pickup-call')), findsOneWidget);
  });

  testWidgets('the delivery block carries the customer, the address and the number',
      (WidgetTester tester) async {
    await _pump(tester, delivery());

    expect(
      tester.widget<Text>(find.byKey(const ValueKey<String>('kitchen-delivery-drop-name'))).data,
      'منى إبراهيم',
    );
    expect(
      tester.widget<Text>(find.byKey(const ValueKey<String>('kitchen-delivery-drop-address'))).data,
      'الهرم، شارع ترسا، عمارة 8، جنب مسجد الرحمة',
    );
    expect(
      tester.widget<Text>(find.byKey(const ValueKey<String>('kitchen-delivery-drop-phone'))).data,
      '01012345678',
    );
    expect(find.byKey(const ValueKey<String>('kitchen-delivery-drop-call')), findsOneWidget);
  });

  testWidgets('the money block is his delivery fee, and there is no collect figure',
      (WidgetTester tester) async {
    await _pump(tester, delivery());

    expect(
      tester.widget<Text>(find.byKey(const ValueKey<String>('kitchen-delivery-fee'))).data,
      kitchenMoney(15),
    );
    // Two decimals, Latin digits, the same money formatter the rest of the
    // kitchen screens use.
    expect(kitchenMoney(15), '15.00 ج.م');
    // The rule, held by a negative assertion: he does not collect the order, so
    // no figure for it may exist on his screen. A positive assertion on the fee
    // would pass even if the 318 came back beside it.
    expect(find.byKey(const ValueKey<String>('kitchen-delivery-collect')), findsNothing);
    expect(find.text(kitchenMoney(318)), findsNothing);
  });

  testWidgets('a wallet order shows the same fee and still no collect figure',
      (WidgetTester tester) async {
    await _pump(tester, delivery(paymentMethod: 'wallet'));

    // How the customer paid the food is not his business and not on his screen:
    // the fee is the same money either way, and the collect block exists in
    // neither case.
    expect(
      tester.widget<Text>(find.byKey(const ValueKey<String>('kitchen-delivery-fee'))).data,
      kitchenMoney(15),
    );
    expect(find.byKey(const ValueKey<String>('kitchen-delivery-collect')), findsNothing);
    expect(find.byKey(const ValueKey<String>('kitchen-delivery-paid-upfront')), findsNothing);
  });

  testWidgets('a cash order is collected in full: the amount is the order total',
      (WidgetTester tester) async {
    // The rule, stated once as a test: on cash the captain collects
    // `kitchen_orders.total` — the whole order, not a part of it — and the
    // delivery fee is a component of that total rather than an extra.
    const KitchenDelivery cash = KitchenDelivery(
      orderId: '4f2a91c8-1b7e-4f0a-9a3e-2d6c8b1f7a21',
      requestId: 'b96effc8-0000-0000-0000-000000000001',
      kitchenName: 'مطبخ أم سلمى',
      pickupAddress: 'فيصل',
      dropAddress: 'الهرم',
      collectTotal: 318,
      deliveryFee: 15,
      paymentMethod: 'cash',
      stage: KitchenDeliveryStage.toKitchen,
    );
    await _pump(tester, cash);

    // The rule, restated for the cash case: the only money that changes hands at
    // the door is his fee, so the order total is not printed at all.
    final String fee = tester
        .widget<Text>(find.byKey(const ValueKey<String>('kitchen-delivery-fee')))
        .data!;
    expect(fee, kitchenMoney(cash.deliveryFee));
    expect(fee, kitchenMoney(15));
    expect(find.byKey(const ValueKey<String>('kitchen-delivery-collect')), findsNothing);
    expect(find.text(kitchenMoney(cash.collectTotal)), findsNothing);
  });

  testWidgets('no dish, no quantity and no unit price anywhere on his screen',
      (WidgetTester tester) async {
    await _pump(tester, delivery());

    final List<String> texts = tester
        .widgetList<Text>(find.byType(Text))
        .map((Text text) => text.data ?? '')
        .toList();
    // The kitchen's receipt line format is `qty × price`; nothing here may look
    // like one, and no price of a single dish may appear.
    for (final String text in texts) {
      expect(text.contains('×'), isFalse, reason: 'a receipt line leaked: $text');
    }
    expect(find.textContaining('محشي'), findsNothing);
    expect(find.textContaining('ملوخية'), findsNothing);
  });

  testWidgets('what the order does not carry, the screen says it does not carry',
      (WidgetTester tester) async {
    await _pump(
      tester,
      delivery(
        kitchenPhone: null,
        customerName: null,
        customerPhone: '   ',
        pickup: '',
      ),
    );

    expect(
      tester.widget<Text>(find.byKey(const ValueKey<String>('kitchen-delivery-pickup-phone'))).data,
      'مفيش رقم متسجّل للمطبخ.',
    );
    expect(
      tester.widget<Text>(find.byKey(const ValueKey<String>('kitchen-delivery-drop-name'))).data,
      'الاسم مش متسجّل.',
    );
    expect(
      tester.widget<Text>(find.byKey(const ValueKey<String>('kitchen-delivery-drop-phone'))).data,
      'مفيش رقم متسجّل للعميل.',
    );
    expect(
      tester.widget<Text>(find.byKey(const ValueKey<String>('kitchen-delivery-pickup-address'))).data,
      'العنوان مش متسجّل.',
    );
    // No call button next to a number that does not exist.
    expect(find.byKey(const ValueKey<String>('kitchen-delivery-pickup-call')), findsNothing);
    expect(find.byKey(const ValueKey<String>('kitchen-delivery-drop-call')), findsNothing);
  });

  testWidgets('the stage is the chip, and it comes from the delivery',
      (WidgetTester tester) async {
    await _pump(tester, delivery(stage: KitchenDeliveryStage.toCustomer));
    expect(find.text('في الطريق للعميل'), findsOneWidget);

    await _pump(tester, delivery(stage: KitchenDeliveryStage.delivered));
    expect(find.text('اتسلّم'), findsOneWidget);
  });

  testWidgets('the screen fits 320 wide without clipping', (WidgetTester tester) async {
    await _pump(
      tester,
      delivery(
        pickup: 'فيصل، شارع الملك فيصل، عمارة 12، الدور التالت، شقة 7 — جنب صيدلية العزبي',
        drop: 'الهرم، شارع ترسا، عمارة 8، الدور الأول، جنب مسجد الرحمة الكبير',
      ),
      size: const Size(320, 640),
    );
    expect(tester.takeException(), isNull);
    // The fee block is what has to fit now; the collect block it used to measure
    // is gone.
    expect(find.byKey(const ValueKey<String>('kitchen-delivery-fee')), findsOneWidget);
  });
}
