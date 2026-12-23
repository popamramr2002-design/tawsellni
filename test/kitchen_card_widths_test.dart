import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';
import 'package:tawsellni/features/kitchens/presentation/widgets/kitchen_widgets.dart';

/// The storefront card on the widths a phone actually reports.
///
/// A blank storefront cost a night: a guest was left on the splash, and every
/// report of "the list is empty" was really a report about the screen behind it.
/// The router fix is the real cure. This test is the cheap half — if a layout
/// change ever leaves the card off the first frame at a phone width, CI fails
/// instead of his phone.
void main() {
  const Kitchen kitchen = Kitchen(
    id: 'a9f13270-3a2c-41be-bb6d-f31d7c8f01be',
    name: 'مطبخ الوعد',
    area: 'فيصل',
    minOrder: 30,
    deliveryFee: 10,
  );
  const List<KitchenDish> dishes = <KitchenDish>[
    KitchenDish(
      id: 'dish-molokhia',
      kitchenId: 'a9f13270-3a2c-41be-bb6d-f31d7c8f01be',
      name: 'ملوخية',
      price: 50,
    ),
  ];

  for (final double width in <double>[320, 360, 390, 430]) {
    testWidgets('the kitchen card draws at ${width.toInt()} wide',
        (WidgetTester tester) async {
      tester.view.devicePixelRatio = 3;
      tester.view.physicalSize = Size(width * 3, 844 * 3);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: ListView(
                children: <Widget>[
                  KitchenCard(
                    kitchen: kitchen,
                    dishes: dishes,
                    onTap: () {},
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final Finder card = find.byKey(
        const ValueKey<String>('kitchen-card-a9f13270-3a2c-41be-bb6d-f31d7c8f01be'),
      );
      expect(card, findsOneWidget, reason: 'no card at $width wide');
      expect(tester.getSize(card).height, greaterThan(100),
          reason: 'the card collapsed at $width wide');
      expect(find.text('مطبخ الوعد'), findsOneWidget);
      expect(find.text('ملوخية'), findsOneWidget);
      // An overflow is painted, not thrown, so it is checked for explicitly.
      expect(tester.takeException(), isNull);
    });
  }
}
