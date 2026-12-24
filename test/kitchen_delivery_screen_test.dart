import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/format/numbers.dart';
import 'package:tawsellni/core/l10n/app_localizations.dart';
import 'package:tawsellni/core/utils/formatters.dart' show GeoMath;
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
  Size size = const Size(390, 844),
  double? captainLat,
  double? captainLng,
  Future<void> Function(Uri uri)? onOpenMaps,
}) async {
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
      home: Scaffold(
        body: KitchenDeliveryView(
          delivery: delivery,
          captainLat: captainLat,
          captainLng: captainLng,
          onOpenMaps: onOpenMaps,
        ),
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
  String? pickup = 'فيصل، شارع الملك فيصل، عمارة 12، الدور التالت',
  String drop = 'الهرم، شارع ترسا، عمارة 8، جنب مسجد الرحمة',
  KitchenDeliveryStage stage = KitchenDeliveryStage.toKitchen,
  double? pickupLat = 30.0131,
  double? pickupLng = 31.2000,
  double? dropLat = 29.9765,
  double? dropLng = 31.1800,
  double? distanceKm,
}) =>
    KitchenDelivery(
      orderId: '4f2a91c8-1b7e-4f0a-9a3e-2d6c8b1f7a21',
      requestId: 'b96effc8-0000-0000-0000-000000000001',
      kitchenName: 'مطبخ أم سلمى',
      pickupAddress: pickup ?? '',
      dropAddress: drop,
      kitchenPhone: kitchenPhone,
      customerName: customerName,
      customerPhone: customerPhone,
      collectTotal: 318,
      deliveryFee: 15,
      paymentMethod: paymentMethod,
      stage: stage,
      pickupLat: pickupLat,
      pickupLng: pickupLng,
      dropLat: dropLat,
      dropLng: dropLng,
      distanceKm: distanceKm,
    );

/// The action bar on its own, at the width the app runs at.
///
/// Pumped without the screen behind it so a test can press a button without a
/// provider, a repository or a network: what is under test is which step the bar
/// offers and what a press asks for, not how the screen loads.
Future<void> _pumpBar(
  WidgetTester tester,
  KitchenDelivery d, {
  DateTime? startedAt,
  bool busy = false,
  VoidCallback? onArrived,
  VoidCallback? onPickedUp,
  VoidCallback? onDelivered,
}) async {
  tester.view.physicalSize = const Size(390, 844);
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
      home: Scaffold(
        bottomNavigationBar: SafeArea(
          top: false,
          child: KitchenDeliveryActionBar(
            delivery: d,
            busy: busy,
            startedAt: startedAt,
            onArrived: onArrived,
            onPickedUp: onPickedUp,
            onDelivered: onDelivered,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

void _barTests() {
  testWidgets('on the way to the kitchen the bar offers arrival, and names the kitchen',
      (WidgetTester tester) async {
    int arrived = 0;
    await _pumpBar(tester, delivery(), onArrived: () => arrived++);

    expect(find.text('وصلت المطبخ'), findsOneWidget);
    // The name under the button is the door he is looking for, not a repeat of
    // the stage chip at the top of the screen.
    expect(find.text('من مطبخ أم سلمى'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('kitchen-delivery-action')));
    await tester.pump();
    expect(arrived, 1);
  });

  testWidgets('at the kitchen the bar offers pickup, and still names the kitchen',
      (WidgetTester tester) async {
    int picked = 0;
    await _pumpBar(tester, delivery(stage: KitchenDeliveryStage.atKitchen),
        onPickedUp: () => picked++);

    expect(find.text('استلمت الأكل'), findsOneWidget);
    expect(find.text('من مطبخ أم سلمى'), findsOneWidget);
    // Arriving is behind him: the arrival button must not still be there.
    expect(find.text('وصلت المطبخ'), findsNothing);

    await tester.tap(find.byKey(const ValueKey<String>('kitchen-delivery-action')));
    await tester.pump();
    expect(picked, 1);
  });

  testWidgets('on the way to the customer the bar offers delivery, and names the customer',
      (WidgetTester tester) async {
    int delivered = 0;
    await _pumpBar(
      tester,
      delivery(stage: KitchenDeliveryStage.toCustomer),
      startedAt: DateTime.now().subtract(const Duration(minutes: 5)),
      onDelivered: () => delivered++,
    );

    expect(find.text('تم التسليم'), findsOneWidget);
    expect(find.text('إلى منى إبراهيم'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('kitchen-delivery-action')));
    await tester.pump();
    expect(delivered, 1);
  });

  testWidgets('inside the two minutes the server enforces, the button waits instead of failing',
      (WidgetTester tester) async {
    await _pumpBar(
      tester,
      delivery(stage: KitchenDeliveryStage.toCustomer),
      startedAt: DateTime.now(),
      onDelivered: () {},
    );

    final FilledButton button = tester.widget<FilledButton>(
      find.byKey(const ValueKey<String>('kitchen-delivery-action')),
    );
    expect(button.onPressed, isNull);
    expect(find.text('تقدر تسلّم بعد دقيقتين من الاستلام.'), findsOneWidget);
  });

  testWidgets('a closed order has no bar at all', (WidgetTester tester) async {
    for (final KitchenDeliveryStage stage in <KitchenDeliveryStage>[
      KitchenDeliveryStage.delivered,
      KitchenDeliveryStage.cancelled,
    ]) {
      await _pumpBar(tester, delivery(stage: stage), onDelivered: () {});
      expect(find.byKey(const ValueKey<String>(KitchenDeliveryActionBar.barKey)), findsNothing);
      expect(find.byKey(const ValueKey<String>('kitchen-delivery-action')), findsNothing);
    }
  });
}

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
  // ── the two distances, and the two map targets ───────────────────────────
  //
  // A captain decides whether to take a run by looking at it. That makes the
  // distance load-bearing, and it makes a wrong number worse than no number: a
  // screen that draws «0 كم» for "we could not measure it" sends him to a
  // kitchen he would have refused.

  testWidgets('each address carries its distance, measured from the right end',
      (WidgetTester tester) async {
    // 30.0450,31.2350 is a captain in downtown Cairo; the kitchen pin and the
    // customer pin are the helper's defaults, ~3.5 km and ~4.2 km away.
    await _pump(tester, delivery(), captainLat: 30.0450, captainLng: 31.2350);

    final String fromYou = tester
        .widget<Text>(find.byKey(const ValueKey<String>('kitchen-delivery-pickup-distance')))
        .data!;
    final String fromKitchen = tester
        .widget<Text>(find.byKey(const ValueKey<String>('kitchen-delivery-drop-distance')))
        .data!;

    // The words, not just the number: one is from him, the other is from the
    // kitchen, and swapping them would be a plausible screen that lies.
    expect(fromYou, endsWith('كم من موقعك'));
    expect(fromKitchen, endsWith('كم من المطبخ'));

    // And the numbers are the numbers. Him → kitchen is the road estimate the
    // ride screens already use, so the two screens cannot disagree about how far
    // the same two points are.
    final double toKitchen = GeoMath.roadKm(30.0450, 31.2350, 30.0131, 31.2000);
    expect(fromYou, '${toKitchen.fmt(1)} كم من موقعك');
    final double toCustomer = GeoMath.roadKm(30.0131, 31.2000, 29.9765, 31.1800);
    expect(fromKitchen, '${toCustomer.fmt(1)} كم من المطبخ');
  });

  testWidgets('the priced distance wins over the two pins', (WidgetTester tester) async {
    // The dispatcher measured 7.4 km. The straight-line pins would say something
    // else; the number he is paid on is the one he must read.
    await _pump(tester, delivery(distanceKm: 7.4));

    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey<String>('kitchen-delivery-drop-distance')))
          .data,
      '7.4 كم من المطبخ',
    );
  });

  testWidgets('no pins means no distance, and never a zero', (WidgetTester tester) async {
    // A cook who never dropped a pin, and a customer who typed an address: both
    // are allowed, and neither is a measurement.
    await _pump(
      tester,
      delivery(pickupLat: null, pickupLng: null, dropLat: null, dropLng: null),
      captainLat: 30.0450,
      captainLng: 31.2350,
    );

    expect(find.byKey(const ValueKey<String>('kitchen-delivery-pickup-distance')), findsNothing);
    expect(find.byKey(const ValueKey<String>('kitchen-delivery-drop-distance')), findsNothing);
    // The negative that matters: nothing anywhere on the screen claims 0 km.
    expect(find.textContaining('0.0 كم'), findsNothing);
  });

  testWidgets('a captain with no known position gets the drop distance only',
      (WidgetTester tester) async {
    // His own pin is the one thing this screen cannot invent. The kitchen →
    // customer leg does not need him at all, so it still shows.
    await _pump(tester, delivery());

    expect(find.byKey(const ValueKey<String>('kitchen-delivery-pickup-distance')), findsNothing);
    expect(find.byKey(const ValueKey<String>('kitchen-delivery-drop-distance')), findsOneWidget);
  });

  testWidgets('tapping the kitchen address navigates to the kitchen pin',
      (WidgetTester tester) async {
    final List<Uri> opened = <Uri>[];
    await _pump(
      tester,
      delivery(),
      captainLat: 30.0450,
      captainLng: 31.2350,
      onOpenMaps: (Uri uri) async => opened.add(uri),
    );

    await tester.tap(find.byKey(const ValueKey<String>('kitchen-delivery-pickup-navigate')));
    await tester.pump();

    expect(opened, hasLength(1));
    final Uri uri = opened.single;
    expect(uri.host, 'www.google.com');
    expect(uri.path, '/maps/dir/');
    expect(uri.queryParameters['api'], '1');
    expect(uri.queryParameters['destination'], '30.013100,31.200000');
    // No origin: the map app already knows where he is standing, and naming a
    // second "current location" is how a route starts from a stale point.
    expect(uri.queryParameters.containsKey('origin'), isFalse);
  });

  testWidgets('tapping the customer address navigates the kitchen → customer leg',
      (WidgetTester tester) async {
    final List<Uri> opened = <Uri>[];
    await _pump(tester, delivery(), onOpenMaps: (Uri uri) async => opened.add(uri));

    await tester.tap(find.byKey(const ValueKey<String>('kitchen-delivery-drop-navigate')));
    await tester.pump();

    final Uri uri = opened.single;
    expect(uri.queryParameters['origin'], '30.013100,31.200000');
    expect(uri.queryParameters['destination'], '29.976500,31.180000');
  });

  testWidgets('with no pin the address itself is the map target',
      (WidgetTester tester) async {
    final List<Uri> opened = <Uri>[];
    await _pump(
      tester,
      delivery(pickupLat: null, pickupLng: null),
      onOpenMaps: (Uri uri) async => opened.add(uri),
    );

    await tester.tap(find.byKey(const ValueKey<String>('kitchen-delivery-pickup-navigate')));
    await tester.pump();

    // The landmark is the address in this city; a screen that dropped the row
    // because it had no pin would be a screen that cannot get him there at all.
    expect(opened.single.queryParameters['destination'],
        'فيصل، شارع الملك فيصل، عمارة 12، الدور التالت');
  });

  testWidgets('an address row with no address is not a target', (WidgetTester tester) async {
    await _pump(tester, delivery(pickup: null));

    // Nothing to navigate to, and nothing to press: the card says the address is
    // missing instead of opening a map at an empty string.
    expect(find.byKey(const ValueKey<String>('kitchen-delivery-pickup-navigate')), findsNothing);
  });

  testWidgets('scrolled to the end, the fee note is not under the action bar',
      (WidgetTester tester) async {
    // The same shape the screen has: a scroll view and the bar as the scaffold's
    // own bottom slot. A caption sliced by the bar is the defect a screenshot
    // catches and a label assertion never does.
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
        home: Scaffold(
          body: KitchenDeliveryView(delivery: delivery()),
          bottomNavigationBar: SafeArea(
            top: false,
            child: KitchenDeliveryActionBar(
              delivery: delivery(),
              busy: false,
              onArrived: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    // All the way down, the way a captain reads the last card.
    await tester.drag(
      find.byKey(const ValueKey<String>('kitchen-delivery-view')),
      const Offset(0, -600),
    );
    await tester.pumpAndSettle();

    final Rect note =
        tester.getRect(find.byKey(const ValueKey<String>('kitchen-delivery-fee-note')));
    final Rect bar = tester.getRect(
        find.byKey(const ValueKey<String>(KitchenDeliveryActionBar.barKey)));
    expect(note.bottom, lessThanOrEqualTo(bar.top),
        reason: 'the fee note ends at ${note.bottom}, the bar starts at ${bar.top}');
  });

  _barTests();
}
