import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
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
Future<void> _pump(
  WidgetTester tester,
  KitchenDelivery delivery, {
  KitchenDeliveryDue? due,
  Size size = const Size(390, 844),
}) async {
  tester.view.physicalSize = size;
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
        home: Scaffold(body: KitchenDeliveryView(delivery: delivery, due: due)),
      ),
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
  testWidgets(
      'the pickup block carries the kitchen, its address and its number',
      (WidgetTester tester) async {
    await _pump(tester, delivery());
    expect(tester.takeException(), isNull);

    expect(
      tester
          .widget<Text>(find
              .byKey(const ValueKey<String>('kitchen-delivery-pickup-name')))
          .data,
      'مطبخ أم سلمى',
    );
    expect(
      tester
          .widget<Text>(find
              .byKey(const ValueKey<String>('kitchen-delivery-pickup-address')))
          .data,
      'فيصل، شارع الملك فيصل، عمارة 12، الدور التالت',
    );
    // No number on the card: the kitchen's number is hers, and this screen is
    // carried into a street. The call is one tap away instead.
    expect(
      tester
          .widget<Text>(find
              .byKey(const ValueKey<String>('kitchen-delivery-pickup-phone')))
          .data,
      isNot(contains('01000000001')),
    );
    expect(find.byKey(const ValueKey<String>('kitchen-delivery-pickup-call')),
        findsOneWidget);
  });

  testWidgets(
      'the delivery block carries the customer, the address and the number',
      (WidgetTester tester) async {
    await _pump(tester, delivery());

    expect(
      tester
          .widget<Text>(
              find.byKey(const ValueKey<String>('kitchen-delivery-drop-name')))
          .data,
      'منى إبراهيم',
    );
    expect(
      tester
          .widget<Text>(find
              .byKey(const ValueKey<String>('kitchen-delivery-drop-address')))
          .data,
      'الهرم، شارع ترسا، عمارة 8، جنب مسجد الرحمة',
    );
    // The customer's number is hers, and it is not printed at her own door.
    expect(
      tester
          .widget<Text>(
              find.byKey(const ValueKey<String>('kitchen-delivery-drop-phone')))
          .data,
      isNot(contains('01012345678')),
    );
    expect(find.byKey(const ValueKey<String>('kitchen-delivery-drop-call')),
        findsOneWidget);
  });

  testWidgets('the money block is the due he collects, with the fee inside it',
      (WidgetTester tester) async {
    // A cash order with nothing paid up front: the due is the whole total.
    await _pump(
      tester,
      delivery(),
      due: const KitchenDeliveryDue(
        total: 318,
        paidAmount: 0,
        dueAmount: 318,
        dueMethod: 'cash',
        reference: 'K-0008',
      ),
    );

    expect(
      tester
          .widget<Text>(
              find.byKey(const ValueKey<String>('kitchen-delivery-collect')))
          .data,
      kitchenMoney(318),
    );
    expect(
      tester
          .widget<Text>(
              find.byKey(const ValueKey<String>('kitchen-delivery-fee')))
          .data,
      kitchenMoney(15),
    );
    // Two decimals, Latin digits, the same money formatter the rest of the
    // kitchen screens use.
    expect(kitchenMoney(318), '318.00 ج.م');
    // «منه» — his 15 is inside the 318, not added to it.
    expect(find.text('منه أجرة التوصيل'), findsOneWidget);
    // Nothing was paid up front, so there is no paid part to name.
    expect(find.byKey(const ValueKey<String>('kitchen-delivery-paid-part')),
        findsNothing);
  });

  testWidgets('a part-paid wallet order collects only the rest',
      (WidgetTester tester) async {
    await _pump(
      tester,
      delivery(paymentMethod: 'wallet'),
      due: const KitchenDeliveryDue(
        total: 318,
        paidAmount: 100,
        dueAmount: 218,
        dueMethod: 'cash',
        reference: 'K-0008',
      ),
    );

    // The number under «هتحصّل» is the due, not the price of the food.
    expect(
      tester
          .widget<Text>(
              find.byKey(const ValueKey<String>('kitchen-delivery-collect')))
          .data,
      kitchenMoney(218),
    );
    // The paid part is named once, so the two numbers add up on screen.
    expect(find.byKey(const ValueKey<String>('kitchen-delivery-paid-part')),
        findsOneWidget);
    // And the total is still there as context, under its own label.
    expect(
      tester
          .widget<Text>(
              find.byKey(const ValueKey<String>('kitchen-delivery-total')))
          .data,
      kitchenMoney(318),
    );
  });

  testWidgets('an unreadable due shows no amount, not the total',
      (WidgetTester tester) async {
    await _pump(tester, delivery(), due: null);

    expect(find.byKey(const ValueKey<String>('kitchen-delivery-collect')),
        findsNothing);
    expect(find.byKey(const ValueKey<String>('kitchen-delivery-total')),
        findsNothing);
    expect(
      find.byKey(const ValueKey<String>('kitchen-delivery-due-unreadable')),
      findsOneWidget,
    );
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
      expect(text.contains('×'), isFalse,
          reason: 'a receipt line leaked: $text');
    }
    expect(find.textContaining('محشي'), findsNothing);
    expect(find.textContaining('ملوخية'), findsNothing);
  });

  testWidgets(
      'what the order does not carry, the screen says it does not carry',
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
      tester
          .widget<Text>(find
              .byKey(const ValueKey<String>('kitchen-delivery-pickup-phone')))
          .data,
      'مفيش رقم متسجّل للمطبخ.',
    );
    expect(
      tester
          .widget<Text>(
              find.byKey(const ValueKey<String>('kitchen-delivery-drop-name')))
          .data,
      'الاسم مش متسجّل.',
    );
    expect(
      tester
          .widget<Text>(
              find.byKey(const ValueKey<String>('kitchen-delivery-drop-phone')))
          .data,
      'مفيش رقم متسجّل للعميل.',
    );
    expect(
      tester
          .widget<Text>(find
              .byKey(const ValueKey<String>('kitchen-delivery-pickup-address')))
          .data,
      'العنوان مش متسجّل.',
    );
    // No call button next to a number that does not exist.
    expect(find.byKey(const ValueKey<String>('kitchen-delivery-pickup-call')),
        findsNothing);
    expect(find.byKey(const ValueKey<String>('kitchen-delivery-drop-call')),
        findsNothing);
  });

  testWidgets('the stage is the chip, and it comes from the delivery',
      (WidgetTester tester) async {
    await _pump(tester, delivery(stage: KitchenDeliveryStage.toCustomer));
    expect(find.text('في الطريق للعميل'), findsOneWidget);

    await _pump(tester, delivery(stage: KitchenDeliveryStage.delivered));
    expect(find.text('اتسلّم'), findsOneWidget);
  });

  testWidgets('the screen fits 320 wide without clipping',
      (WidgetTester tester) async {
    await _pump(
      tester,
      delivery(
        pickup:
            'فيصل، شارع الملك فيصل، عمارة 12، الدور التالت، شقة 7 — جنب صيدلية العزبي',
        drop: 'الهرم، شارع ترسا، عمارة 8، الدور الأول، جنب مسجد الرحمة الكبير',
      ),
      due: const KitchenDeliveryDue(
        total: 318,
        paidAmount: 100,
        dueAmount: 218,
        dueMethod: 'cash',
        reference: 'K-0008',
      ),
      size: const Size(320, 640),
    );
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey<String>('kitchen-delivery-collect')),
        findsOneWidget);
  });
}
