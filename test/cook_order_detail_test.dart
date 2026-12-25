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

  /// The captain's due is a read of its own; this fake answers the cook's
  /// sheet, where it is never asked for.
  @override
  Future<KitchenDeliveryDue?> deliveryDue(String requestId) async => null;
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
      expect(find.text('${item.qty} × ${kitchenMoney(item.unitPrice)}'), findsOneWidget,
          reason: 'quantity and unit price of ${item.dishId}');
    }

    // At quantity one the row prints the price once: the line total is the
    // number already under the name, and the cart settled that rule on
    // 2026-12-24. At two it is new information and it is drawn — on the dish's
    // own row, not on the line above it.
    for (final KitchenOrderItem item in order.items) {
      final Finder lineTotal =
          find.byKey(ValueKey<String>('cook-order-line-${item.dishId}'));
      if (item.qty > 1) {
        expect(lineTotal, findsOneWidget, reason: 'line total of ${item.dishId}');
        expect(tester.widget<Text>(lineTotal).data, kitchenMoney(item.total));
      } else {
        expect(lineTotal, findsNothing, reason: 'a repeated price on ${item.dishId}');
      }
    }

    // The delivery line is added to the food total, so it is «أجرة التوصيل» and
    // never «منه أجرة التوصيل» — that word belongs on the captain's card, where
    // the fee really is inside the amount he collects.
    expect(find.text('أجرة التوصيل'), findsOneWidget);
    expect(find.text('منه أجرة التوصيل'), findsNothing);

    // The total is the one on the order row, not a sum done on the screen.
    final Text total = tester.widget<Text>(
      find.byKey(const ValueKey<String>('cook-order-detail-total')),
    );
    expect(total.data, kitchenMoney(order.total));
    expect(order.total, 223);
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
    final Finder total =
        find.byKey(const ValueKey<String>('cook-order-line-dish-mahshi'));
    expect(total, findsOneWidget);
    expect((baselineOf(total) - baselineOf(name)).abs(), lessThan(1.5),
        reason: 'the total is off the dish\'s baseline');
    // And it is on the dish's row, not above it: the two boxes overlap
    // vertically, which they cannot do if the number sits on the heading's line.
    final Rect nameBox = tester.getRect(name);
    final Rect totalBox = tester.getRect(total);
    expect(totalBox.top, greaterThan(nameBox.top - nameBox.height));
    expect(totalBox.bottom, greaterThan(nameBox.top));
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

    testWidgets('a captain on his way: his name, when he lands, and no number',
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
      // The number is his, and this sheet is not a private place: it is read
      // over a shoulder, screenshotted into a group, and copied out by hand.
      // The call button is the way to reach him without it.
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey<String>('cook-order-handover-phone')))
            .data,
        isNot(contains('01098765432')),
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

    testWidgets('a captain with no number recorded is still somebody she can ring',
        (WidgetTester tester) async {
      // The call goes through the order's parties, not through a number, so a
      // missing number no longer takes the call button with it. It used to, and
      // that was the defect: the one screen where the number mattered printed
      // it, and the case where it was absent left her stuck.
      await pumpSheet(
        tester,
        const KitchenHandover(
          stage: KitchenHandoverStage.coming,
          captainName: 'أحمد سيد',
        ),
      );
      expect(find.byKey(const ValueKey<String>('cook-order-handover-call')), findsOneWidget);
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey<String>('cook-order-handover-phone')))
            .data,
        isNot(contains('01')),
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
    expect(find.byKey(const ValueKey<String>('cook-order-detail-total')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('cook-order-handover-phone')), findsOneWidget);
  });
}
