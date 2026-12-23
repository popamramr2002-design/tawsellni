import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/features/kitchens/presentation/widgets/kitchen_widgets.dart';

/// The placeholder on a dish or kitchen photo.
///
/// It exists so a dish with no photo, or a broken URL, never leaves an empty
/// grey box. The screenshot harness renders it as two odd glyphs; this test
/// states what the widget actually asks for, which is the part code controls.
void main() {
  testWidgets('a dish with no photo shows the restaurant placeholder', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Center(child: KitchenImage(url: null, height: 52, width: 52)),
        ),
      ),
    );
    expect(find.byType(Image), findsNothing);
    expect(find.byIcon(Icons.restaurant_rounded), findsOneWidget);
  });

  testWidgets('a dish with a photo shows the photo', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Center(child: KitchenImage(url: 'https://example.invalid/a.jpg', height: 52)),
        ),
      ),
    );
    expect(find.byType(Image), findsOneWidget);
    expect(find.byIcon(Icons.restaurant_rounded), findsNothing);
  });
}
