import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/l10n/app_localizations.dart';
import 'package:tawsellni/features/kitchens/data/demo_kitchen_repository.dart';
import 'package:tawsellni/features/kitchens/data/kitchen_order_roles_api.dart';
import 'package:tawsellni/features/kitchens/data/kitchen_repository.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_order_roles.dart';
import 'package:tawsellni/features/kitchens/presentation/cook_orders_screen.dart';
import 'package:tawsellni/features/kitchens/presentation/widgets/cook_order_detail.dart';
import 'package:tawsellni/features/kitchens/presentation/widgets/kitchen_widgets.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_order_roles_providers.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';

/// One order, two people, two halves.
///
/// He asked for the order screen to be split: the kitchen gets the food and the
/// man coming for it, the captain gets the two doors and the money. These are
/// the tests for the kitchen's half — the items with their unit prices, the
/// notes, the handover state, and the captain's number. The customer's name, the
/// customer's address and the customer's number are asserted *absent*, because a
/// screen that shows them is the defect this split exists to fix.
///
/// Fixed pumps, not `pumpAndSettle`: the sheet polls the handover every 25
/// seconds, so a settle would never see the tree come to rest.
Future<void> _pump(WidgetTester tester) async {
  for (int i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

/// The server read, answered from the test instead of Supabase.
///
/// `value == null` is the case worth having: it is what the sheet sees when the
/// function has not been deployed or the connection dropped, and it must read as
/// "we cannot see the captain's state", never as "no captain yet".
class _FakeRoles implements KitchenOrderRolesReader {
  _FakeRoles(this.value);

  final KitchenHandover? value;
  int handoverCalls = 0;

  @override
  Future<KitchenHandover?> handover(String orderId) async {
    handoverCalls++;
    return value;
  }

  @override
  Future<KitchenDelivery?> delivery(String requestId) async => null;
}

void main() {
  const String kitchenId = 'kitchen-umm-salma';

  Future<List<KitchenOrder>> orders(KitchenRepository repo) =>
      repo.kitchenOrdersFor(kitchenId);

  Widget app(Widget home, _FakeRoles roles, {KitchenRepository? repo}) => ProviderScope(
        overrides: <Override>[
          if (repo != null) kitchenRepositoryProvider.overrideWithValue(repo),
          kitchenOrderRolesApiProvider.overrideWithValue(roles),
        ],
        child: MaterialApp(
          locale: const Locale('ar', 'EG'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: home,
        ),
      );

  Future<void> pump(
    WidgetTester tester,
    KitchenRepository repo, {
    KitchenHandover? handover,
  }) async {
    // A phone, not the 800×600 default: the sheet has to fit 390 wide.
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      app(const CookOrdersScreen(), _FakeRoles(handover), repo: repo),
    );
    await _pump(tester);
  }

  Future<void> openFirstOrder(WidgetTester tester, KitchenRepository repo) async {
    final KitchenOrder order = (await orders(repo)).first;
    final Finder card = find.byKey(ValueKey<String>('cook-order-${order.id}'));
    expect(card, findsOneWidget);
    await tester.tap(card);
    await _pump(tester);
  }

  testWidgets('tapping an order opens its details: the items, their prices, the total',
      (WidgetTester tester) async {
    final DemoKitchenRepository repo = DemoKitchenRepository();
    await pump(tester, repo);
    final KitchenOrder order = (await orders(repo)).first;

    expect(find.byKey(const ValueKey<String>('cook-order-detail')), findsNothing);
    await openFirstOrder(tester, repo);
    expect(tester.takeException(), isNull);

    expect(find.byKey(const ValueKey<String>('cook-order-detail')), findsOneWidget);

    // Every line, with the quantity and the price of one, so she can check it
    // against her own menu.
    for (final KitchenOrderItem item in order.items) {
      expect(find.text(item.name), findsWidgets, reason: 'line ${item.dishId}');
    }

    // The items are a table now: one header row naming the four columns, then a
    // row per dish whose quantity, unit price and line total sit in their own
    // columns. Four is the order he named — what it is, how many, what one
    // costs, what the line comes to — and it is the order a person checks an
    // order in.
    // Read off the header cells by key: «الإجمالي» is also the label on two
    // money rows below, so "the word appears once" was never the assertion —
    // "the column is named" is.
    const Map<String, String> columns = <String, String>{
      'cook-order-column-item': 'الصنف',
      'cook-order-column-qty': 'الكمية',
      'cook-order-column-price': 'السعر',
      'cook-order-column-total': 'الإجمالي',
    };
    columns.forEach((String key, String label) {
      expect(
        tester.widget<Text>(find.byKey(ValueKey<String>(key))).data,
        label,
        reason: 'the header names $key',
      );
    });
    for (final KitchenOrderItem item in order.items) {
      final Finder row =
          find.byKey(ValueKey<String>('cook-order-line-${item.dishId}'));
      expect(row, findsOneWidget, reason: 'row of ${item.dishId}');
      expect(
        find.descendant(of: row, matching: find.text(item.name)),
        findsOneWidget,
        reason: 'the dish name is in its own row',
      );
      expect(
        find.descendant(of: row, matching: find.text('${item.qty}')),
        findsOneWidget,
        reason: 'the quantity sits in the quantity column',
      );
      // Found by the key on each cell, not by its text: a one-quantity line has
      // the same number in the price column and the total column, so "the text
      // appears once in this row" stopped being a question with one answer the
      // moment the fourth column arrived.
      expect(
        tester
            .widget<Text>(
                find.byKey(ValueKey<String>('cook-order-line-price-${item.dishId}')))
            .data,
        kitchenMoney(item.unitPrice),
        reason: 'the unit price sits in the price column',
      );
      expect(
        tester
            .widget<Text>(
                find.byKey(ValueKey<String>('cook-order-line-total-${item.dishId}')))
            .data,
        kitchenMoney(item.total),
        reason: 'the line total sits in the total column',
      );
    }

    // Her sheet carries the food and what the food is worth to her, and nothing
    // else. The delivery fee, the service fee and the order total are the
    // customer's numbers and the platform's; a number she is not entitled to
    // does not belong on her screen.
    expect(find.text('أجرة التوصيل'), findsNothing);
    expect(find.text('رسوم الخدمة'), findsNothing);
    final Text foodTotal = tester.widget<Text>(
      find.byKey(const ValueKey<String>('cook-order-food-total')),
    );
    // The sum of the dishes she is cooking, not the order's total: the order
    // total carries the delivery and the service fee, which are not hers.
    expect(foodTotal.data, kitchenMoney(order.subtotal));
  });

  testWidgets('the stage comes from the order row', (WidgetTester tester) async {
    final DemoKitchenRepository repo = DemoKitchenRepository();
    await pump(tester, repo);
    final List<KitchenOrder> list = await orders(repo);
    final KitchenOrder second = list[1];
    expect(second.status, KitchenOrderStatus.preparing);

    await tester.tap(find.byKey(ValueKey<String>('cook-order-${second.id}')));
    await _pump(tester);

    // «بيتجهّز» — the label for the state the row actually carries. Scoped to
    // the sheet: the card behind it carries the same chip.
    final Finder sheet = find.byKey(const ValueKey<String>('cook-order-detail'));
    expect(
      find.descendant(of: sheet, matching: find.byKey(const ValueKey<String>('order-status-preparing'))),
      findsOneWidget,
    );
    expect(
      find.descendant(of: sheet, matching: find.text('بيتجهّز')),
      findsOneWidget,
    );
    // And the time the order was placed, from the row's own created_at.
    expect(
      find.byKey(const ValueKey<String>('cook-order-detail-placed-at')),
      findsOneWidget,
    );
  });

  testWidgets('the customer is not on the kitchen sheet: no name, no address, no number',
      (WidgetTester tester) async {
    // The order carries all three, because the checkout collected them. The
    // sheet must show none of them: the captain delivers, so the kitchen has no
    // use for them and every one of them is a leak.
    final KitchenOrder order = KitchenOrder(
      id: 'ffffffff-1111-2222-3333-444444444444',
      userId: 'demo-customer-9',
      kitchenId: kitchenId,
      status: KitchenOrderStatus.accepted,
      subtotal: 70,
      deliveryFee: 15,
      serviceFee: 3,
      total: 88,
      items: const <KitchenOrderItem>[
        KitchenOrderItem(dishId: 'dish-1', name: 'ملوخية', qty: 1, unitPrice: 70),
      ],
      address: const KitchenAddress(
        id: 'demo-address',
        label: 'البيت',
        details: 'فيصل، شارع الملك فيصل، عمارة 12',
        phone: '01012345678',
        isDefault: true,
      ),
      paymentMethod: 'cash',
      createdAt: DateTime(2026, 12, 23, 13, 20),
      customerName: 'منى إبراهيم',
    );

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(
      Scaffold(body: CookOrderDetailSheet(order: order)),
      _FakeRoles(const KitchenHandover(stage: KitchenHandoverStage.searching)),
    ));
    await _pump(tester);

    expect(tester.takeException(), isNull);
    expect(find.text('منى إبراهيم'), findsNothing);
    expect(find.textContaining('شارع الملك فيصل'), findsNothing);
    expect(find.text('01012345678'), findsNothing);
    expect(find.textContaining('01012345678'), findsNothing);
    // Her own account id is not a thing the kitchen needs either.
    expect(find.textContaining(order.userId), findsNothing);
  });

  testWidgets('the line total hangs on the dish name\'s baseline, not above it',
      (WidgetTester tester) async {
    // He blew this block up 3× and found the total floating between the section
    // heading and the dish. Tops were aligned and the two type sizes differ, so
    // the number rode high. Measured, not eyeballed: the two baselines have to
    // be the same line.
    final KitchenOrder order = KitchenOrder(
      id: '4f2a91c8-1b7e-4f0a-9a3e-2d6c8b1f7a21',
      userId: 'demo-customer-1',
      kitchenId: kitchenId,
      status: KitchenOrderStatus.preparing,
      subtotal: 300,
      deliveryFee: 15,
      serviceFee: 3,
      total: 318,
      items: const <KitchenOrderItem>[
        KitchenOrderItem(dishId: 'dish-mahshi', name: 'محشي ورق عنب', qty: 2, unitPrice: 95),
      ],
      address: const KitchenAddress(id: 'a', label: '', details: 'فيصل'),
      paymentMethod: 'cash',
    );

    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(
      Scaffold(body: CookOrderDetailSheet(order: order)),
      _FakeRoles(const KitchenHandover(stage: KitchenHandoverStage.searching)),
    ));
    await _pump(tester);

    double baselineOf(Finder finder) {
      final Text text = tester.widget<Text>(finder);
      final TextPainter painter = TextPainter(
        text: TextSpan(text: text.data, style: text.style),
        textDirection: TextDirection.rtl,
      )..layout();
      final double distance =
          painter.computeDistanceToActualBaseline(TextBaseline.alphabetic);
      painter.dispose();
      return tester.getTopLeft(finder).dy + distance;
    }

    final Finder name = find.text('محشي ورق عنب');
    final Finder row =
        find.byKey(const ValueKey<String>('cook-order-line-dish-mahshi'));
    expect(row, findsOneWidget);
    // The price now sits in its own column of the row, so it is that Text whose
    // baseline has to be the dish name's.
    final Finder price =
        find.descendant(of: row, matching: find.text(kitchenMoney(95)));
    expect(price, findsOneWidget);
    expect((baselineOf(price) - baselineOf(name)).abs(), lessThan(1.5),
        reason: 'the price is off the dish\'s baseline');
    // And it is on the dish's row, not above it: the two boxes overlap
    // vertically, which they cannot do if the number sits on the heading's line.
    final Rect nameBox = tester.getRect(name);
    final Rect priceBox = tester.getRect(price);
    expect(priceBox.top, greaterThan(nameBox.top - nameBox.height));
    expect(priceBox.bottom, greaterThan(nameBox.top));
  });

  group('the handover block', () {
    KitchenOrder order() => KitchenOrder(
          id: '4f2a91c8-1b7e-4f0a-9a3e-2d6c8b1f7a21',
          userId: 'demo-customer-1',
          kitchenId: kitchenId,
          status: KitchenOrderStatus.preparing,
          subtotal: 205,
          deliveryFee: 15,
          serviceFee: 3,
          total: 223,
          items: const <KitchenOrderItem>[
            KitchenOrderItem(dishId: 'dish-1', name: 'محشي', qty: 1, unitPrice: 205),
          ],
          address: const KitchenAddress(id: 'a', label: '', details: 'فيصل'),
          paymentMethod: 'cash',
          createdAt: DateTime(2026, 12, 23, 22, 30),
        );

    Future<void> pumpSheet(WidgetTester tester, KitchenHandover? handover) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(app(
        Scaffold(body: CookOrderDetailSheet(order: order())),
        _FakeRoles(handover),
      ));
      await _pump(tester);
    }

    String state(WidgetTester tester) => tester
        .widget<Text>(find.byKey(const ValueKey<String>('cook-order-handover-state')))
        .data!;

    testWidgets('no answer is said out loud, not guessed', (WidgetTester tester) async {
      await pumpSheet(tester, null);
      expect(
        find.byKey(const ValueKey<String>('cook-order-handover-state')),
        findsNothing,
      );
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey<String>('cook-order-handover-unknown')))
            .data,
        'مش قادرين نعرف حالة الكابتن دلوقتي.',
      );
    });

    testWidgets('not dispatched and searching are different sentences',
        (WidgetTester tester) async {
      await pumpSheet(tester, const KitchenHandover(stage: KitchenHandoverStage.notDispatched));
      expect(state(tester), 'الطلب لسه في المطبخ — ما اتبعتش لكابتن.');

      await pumpSheet(tester, const KitchenHandover(stage: KitchenHandoverStage.searching));
      expect(state(tester), 'بندور على كابتن يستلم الأكل.');
    });

    testWidgets('a captain on his way: his name, when he lands, and his number',
        (WidgetTester tester) async {
      await pumpSheet(
        tester,
        const KitchenHandover(
          stage: KitchenHandoverStage.coming,
          captainName: 'أحمد سيد',
          captainPhone: '01098765432',
          etaMinutes: 12,
        ),
      );

      expect(state(tester), 'أحمد سيد جاي يستلم منك.');
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey<String>('cook-order-handover-eta')))
            .data,
        'يوصل خلال 12 دقيقة.',
      );
      // The number is his, in Latin digits, with the one action it is for.
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey<String>('cook-order-handover-phone')))
            .data,
        '01098765432',
      );
      expect(find.byKey(const ValueKey<String>('cook-order-handover-call')), findsOneWidget);
    });

    testWidgets('at the door and on the way are their own sentences',
        (WidgetTester tester) async {
      await pumpSheet(
        tester,
        const KitchenHandover(
          stage: KitchenHandoverStage.atTheKitchen,
          captainName: 'أحمد سيد',
          captainPhone: '01098765432',
        ),
      );
      expect(state(tester), 'أحمد سيد وصل المطبخ ومستني.');

      await pumpSheet(
        tester,
        const KitchenHandover(
          stage: KitchenHandoverStage.onTheWay,
          captainName: 'أحمد سيد',
          captainPhone: '01098765432',
        ),
      );
      expect(state(tester), 'الأكل مشي مع الكابتن، وهو في الطريق للعميل.');
    });

    testWidgets('a captain with no number recorded says so instead of drawing an empty row',
        (WidgetTester tester) async {
      await pumpSheet(
        tester,
        const KitchenHandover(
          stage: KitchenHandoverStage.coming,
          captainName: 'أحمد سيد',
        ),
      );
      expect(find.byKey(const ValueKey<String>('cook-order-handover-phone')), findsNothing);
      expect(find.byKey(const ValueKey<String>('cook-order-handover-call')), findsNothing);
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey<String>('cook-order-handover-no-phone')))
            .data,
        'مفيش رقم متسجّل للكابتن.',
      );
    });
  });

  testWidgets('the sheet fits 320 wide without clipping', (WidgetTester tester) async {
    // The narrowest screen the owner named. A long dish name and a long captain
    // name beside a call button are the two things that push a row over.
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final KitchenOrder long = KitchenOrder(
      id: 'abcdef12-3456-7890-abcd-ef1234567890',
      userId: 'demo-customer-1',
      kitchenId: kitchenId,
      status: KitchenOrderStatus.pending,
      subtotal: 1250,
      deliveryFee: 15,
      serviceFee: 3,
      total: 1268,
      items: const <KitchenOrderItem>[
        KitchenOrderItem(
          dishId: 'dish-1',
          name: 'محشي ورق عنب باللحمة المفرومة وصينية كبيرة للتوصيل',
          qty: 3,
          unitPrice: 416.67,
        ),
      ],
      address: const KitchenAddress(
        id: 'demo-address',
        label: 'البيت',
        details: 'فيصل، شارع الملك فيصل، عمارة 12',
        isDefault: true,
      ),
      paymentMethod: 'cash',
      createdAt: DateTime(2026, 12, 23, 13, 50),
    );
    await tester.pumpWidget(app(
      Scaffold(body: CookOrderDetailSheet(order: long)),
      _FakeRoles(const KitchenHandover(
        stage: KitchenHandoverStage.coming,
        captainName: 'محمد عبد الرحمن السيد',
        captainPhone: '01098765432',
        etaMinutes: 9,
      )),
    ));
    await _pump(tester);
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey<String>('cook-order-food-total')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('cook-order-handover-phone')), findsOneWidget);
  });
}
