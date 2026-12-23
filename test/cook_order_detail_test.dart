import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/l10n/app_localizations.dart';
import 'package:tawsellni/features/kitchens/data/demo_kitchen_repository.dart';
import 'package:tawsellni/features/kitchens/data/kitchen_repository.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';
import 'package:tawsellni/features/kitchens/presentation/cook_orders_screen.dart';
import 'package:tawsellni/features/kitchens/presentation/widgets/cook_order_detail.dart';
import 'package:tawsellni/features/kitchens/presentation/widgets/kitchen_widgets.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';

/// Tapping an order used to do nothing, which is the shape of a screen that
/// looks finished and is not: he opened «طلبات المطبخ» and asked whether the
/// order shows its details. It should, so this is the test that it does — with
/// the lines, their unit prices, the total the server wrote, and the address the
/// customer chose, and with no phone number anywhere on it.
/// Fixed pumps, not `pumpAndSettle`: the panel polls every 25 seconds, so a
/// settle would never see the tree come to rest.
Future<void> _pump(WidgetTester tester) async {
  for (int i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

void main() {
  const String kitchenId = 'kitchen-umm-salma';

  Future<List<KitchenOrder>> orders(KitchenRepository repo) =>
      repo.kitchenOrdersFor(kitchenId);

  Future<void> pump(WidgetTester tester, KitchenRepository repo) async {
    // A phone, not the 800×600 default: the sheet has to fit 390 wide.
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[kitchenRepositoryProvider.overrideWithValue(repo)],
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

    // The total is the one on the order row, not a sum done on the screen.
    final Text total = tester.widget<Text>(
      find.byKey(const ValueKey<String>('cook-order-detail-total')),
    );
    expect(total.data, kitchenMoney(order.total));
    expect(order.total, 223);
  });

  testWidgets('the stage comes from the order row, and the address from the order',
      (WidgetTester tester) async {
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
    // The address the customer chose, in their words.
    final Text address = tester.widget<Text>(
      find.byKey(const ValueKey<String>('cook-order-detail-address')),
    );
    expect(address.data, second.address.details);
    // And the time the order was placed, from the row's own created_at.
    expect(
      find.byKey(const ValueKey<String>('cook-order-detail-placed-at')),
      findsOneWidget,
    );
  });

  testWidgets('a name on the order is shown as the customer', (WidgetTester tester) async {
    final DemoKitchenRepository repo = DemoKitchenRepository();
    await pump(tester, repo);
    final KitchenOrder order = (await orders(repo)).first;
    expect(order.customerName, isNotNull);

    await openFirstOrder(tester, repo);
    final Text name = tester.widget<Text>(
      find.byKey(const ValueKey<String>('cook-order-detail-customer')),
    );
    expect(name.data, order.customerName);
  });

  testWidgets('an order with no name shows the address alone, and no placeholder',
      (WidgetTester tester) async {
    // `customer_name` arrived after the table did, so every older order is in
    // this state. It must look deliberate: the block is absent, not filled with
    // «غير معروف».
    final KitchenOrder unnamed = KitchenOrder(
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
        label: '',
        details: 'فيصل',
        isDefault: true,
      ),
      paymentMethod: 'cash',
      createdAt: DateTime(2026, 12, 23, 13, 20),
    );
    expect(unnamed.customerName, isNull);

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('ar', 'EG'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(body: CookOrderDetailSheet(order: unnamed)),
        ),
      ),
    );
    await _pump(tester);
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey<String>('cook-order-detail-customer')), findsNothing);
    expect(find.text('غير معروف'), findsNothing);
    // The address still carries who and where.
    expect(
      tester.widget<Text>(find.byKey(const ValueKey<String>('cook-order-detail-address'))).data,
      'فيصل',
    );
  });

  testWidgets('the sheet fits 320 wide without clipping', (WidgetTester tester) async {
    // The narrowest screen the owner named. A long address and a long dish name
    // are the two things that push a row over, so both are here.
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
        details: 'فيصل، شارع الملك فيصل، عمارة ١٢، الدور الثالث، شقة ٧ — جنب صيدلية العزبي',
        isDefault: true,
      ),
      paymentMethod: 'cash',
      createdAt: DateTime(2026, 12, 23, 13, 50),
    );
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('ar', 'EG'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(body: CookOrderDetailSheet(order: long)),
        ),
      ),
    );
    await _pump(tester);
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey<String>('cook-order-detail-total')), findsOneWidget);
  });

  testWidgets('the kitchen sees no phone number and no customer id',
      (WidgetTester tester) async {
    final DemoKitchenRepository repo = DemoKitchenRepository();
    await pump(tester, repo);
    await openFirstOrder(tester, repo);

    final List<String> texts = tester
        .widgetList<Text>(find.byType(Text))
        .map((Text text) => text.data ?? '')
        .toList();

    // A phone number is nine digits or more in a row; nothing on this sheet is
    // allowed to look like one.
    final RegExp phoneLike = RegExp(r'\+?\d{9,}');
    for (final String text in texts) {
      expect(phoneLike.hasMatch(text), isFalse, reason: 'phone-like text: $text');
    }
    // The customer's id is not shown either: the kitchen needs who and where,
    // not an account identifier.
    final KitchenOrder order = (await orders(repo)).first;
    expect(find.text(order.userId), findsNothing);
    expect(texts.join(' ').contains(order.userId), isFalse);
  });
}
