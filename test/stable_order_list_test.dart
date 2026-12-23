import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/l10n/app_localizations.dart';
import 'package:tawsellni/core/theme/app_colors.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';
import 'package:tawsellni/features/kitchens/presentation/widgets/stable_order_list.dart';

/// A list that re-orders itself under a finger opens the wrong order.
///
/// The report that started this: the card behind the sheet said one order number
/// and the sheet said another. Both read the same six characters of the same
/// field, so the row under the finger had changed between reading and tapping.
void main() {
  KitchenOrder order(String id, {String name = 'طلب'}) => KitchenOrder(
        id: id,
        userId: 'u1',
        kitchenId: 'k1',
        status: KitchenOrderStatus.pending,
        items: const <KitchenOrderItem>[],
        address: const KitchenAddress(id: 'a1', label: 'البيت', details: 'الجيزة — شارع'),
        paymentMethod: 'cash',
        subtotal: 100,
        deliveryFee: 15,
        serviceFee: 3,
        total: 118,
        createdAt: DateTime(2026, 12, 23, 15, 0),
        customerName: name,
      );

  Widget host(List<KitchenOrder> orders) => MaterialApp(
        locale: const Locale('ar', 'EG'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Scaffold(
          body: StableOrderList(
            kitchenId: 'k1',
            orders: orders,
            itemBuilder: (BuildContext context, KitchenOrder o) => SizedBox(
              key: ValueKey<String>('row-${o.id}'),
              height: 40,
              child: Text(o.id),
            ),
          ),
        ),
      );

  setUp(() => AppColors.applyTheme(AppColors.tokens));

  testWidgets('a new order waits behind a bar instead of pushing rows down',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(host(<KitchenOrder>[order('b'), order('a')]));
    await tester.pump();
    expect(find.byKey(const ValueKey<String>('cook-orders-new-bar')), findsNothing);

    // The poll brings a newer order at the top.
    await tester.pumpWidget(host(<KitchenOrder>[order('c'), order('b'), order('a')]));
    await tester.pump();

    // The rows she was looking at have not moved, and the new one is announced.
    expect(find.byKey(const ValueKey<String>('cook-orders-new-bar')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('cook-orders-new-count')), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('row-c')), findsNothing);
    final Offset b = tester.getTopLeft(find.byKey(const ValueKey<String>('row-b')));
    final Offset a = tester.getTopLeft(find.byKey(const ValueKey<String>('row-a')));
    expect(b.dy, lessThan(a.dy), reason: 'b was above a and stays above a');

    // Tapping the bar merges them, newest first.
    await tester.tap(find.byKey(const ValueKey<String>('cook-orders-new-bar')));
    await tester.pump();
    expect(find.byKey(const ValueKey<String>('cook-orders-new-bar')), findsNothing);
    final Offset c = tester.getTopLeft(find.byKey(const ValueKey<String>('row-c')));
    final Offset b2 = tester.getTopLeft(find.byKey(const ValueKey<String>('row-b')));
    expect(c.dy, lessThan(b2.dy));
  });
}
