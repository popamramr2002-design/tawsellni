import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/l10n/app_localizations.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';
import 'package:tawsellni/features/kitchens/presentation/kitchen_order_screen.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';

/// The numbers on the order screen are what a cook reads back to a customer on
/// the phone, so they have to add up on the screen itself.
///
/// This is not the maths test next door: it reads the four rows as they are
/// printed, and it would have caught the night an order showed «إجمالي الأكل
/// 50» and «التوصيل 15» above «الإجمالي 68» with no line for the missing 3.
void main() {
  const KitchenOrder order = KitchenOrder(
    id: 'o1',
    userId: 'u1',
    kitchenId: 'k1',
    status: KitchenOrderStatus.accepted,
    subtotal: 50,
    deliveryFee: 15,
    serviceFee: 3,
    discount: 0,
    total: 68,
    items: <KitchenOrderItem>[],
    address: KitchenAddress(id: 'a1', label: 'البيت', details: 'فيصل'),
    paymentMethod: 'cash',
  );

  testWidgets('the printed lines add up to the printed total',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          kitchenOrderProvider(order.id).overrideWith((ref) => Stream<KitchenOrder?>.value(order)),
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
          home: KitchenOrderScreen(orderId: 'o1'),
        ),
      ),
    );
    // The order arrives through a stream, so the first frames are the loading
    // skeleton. Settle before reading the rows.
    await tester.pumpAndSettle();

    double printed(String key) {
      final Finder finder = find.byKey(ValueKey<String>(key));
      expect(finder, findsOneWidget, reason: 'the $key line is missing from the order screen');
      final Text text = tester.widget<Text>(finder);
      final String digits = (text.data ?? '')
          .replaceAll(RegExp(r'[^0-9.,-]'), '')
          .replaceAll(',', '');
      expect(digits, isNotEmpty, reason: 'the $key line prints no number');
      return double.parse(digits);
    }

    final double subtotal = printed('kitchen-order-subtotal');
    final double delivery = printed('kitchen-order-delivery');
    final double service = printed('kitchen-order-service');
    final double total = printed('kitchen-order-total');

    // The fee has to be a row of its own: a total that is bigger than its lines
    // is money that appears from nowhere.
    expect(service, 3);
    expect(subtotal + delivery + service, closeTo(total, 0.001),
        reason: 'the lines do not add up to the total that is printed under them');
  });
}
