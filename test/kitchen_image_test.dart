import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/theme/app_colors.dart';
import 'package:tawsellni/features/kitchens/presentation/widgets/kitchen_widgets.dart';

/// The placeholder on a dish or kitchen photo.
///
/// It exists so a dish with no photo, or a broken URL, never leaves an empty
/// grey box. The screenshot harness renders it as two odd glyphs; this test
/// states what the widget actually asks for, which is the part code controls.
void main() {
  testWidgets('a dish with no photo shows the restaurant placeholder',
      (WidgetTester tester) async {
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

  testWidgets('a dish with a photo shows the photo',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Center(
              child: KitchenImage(
                  url: 'https://example.invalid/a.jpg', height: 52)),
        ),
      ),
    );
    expect(find.byType(Image), findsOneWidget);
    expect(find.byIcon(Icons.restaurant_rounded), findsNothing);
  });

  // The morning a marketplace opens, every dish in it has no photo. A grey box
  // with a fork in it is what a customer reads as a broken picture; the dish's
  // own first letter on a tinted tile reads as a design for a dish whose photo
  // is not in yet. These cases pin that state, because it is the state the
  // whole catalogue is in on day one and the first thing anyone sees.
  testWidgets('a dish with no photo carries its own first letter, not an icon',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Center(
            child: KitchenImage(
                url: null,
                height: 76,
                width: 104,
                fallbackLabel: 'مكرونة بشاميل'),
          ),
        ),
      ),
    );
    expect(find.text('م'), findsOneWidget);
    expect(find.byIcon(Icons.restaurant_rounded), findsNothing);
    expect(find.byIcon(Icons.rice_bowl_rounded), findsNothing);
    // The tile is the brand's tint for this name, not the grey of a control
    // that is switched off.
    final Container tile = tester.widget<Container>(
        find.byKey(const ValueKey<String>('kitchen-image-monogram')));
    expect(tile.color, AppColors.photoTintFor('مكرونة بشاميل'));
    expect(tile.color, isNot(AppColors.surfaceMuted));
  });

  testWidgets('a broken photo URL falls back to the letter too',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Center(
            child: KitchenImage(
                url: 'https://example.invalid/missing.jpg',
                height: 64,
                width: 64,
                fallbackLabel: 'كرنب'),
          ),
        ),
      ),
    );
    await tester.pump();
    // The box the image is loading into is opaque and carries no glyph, so the
    // letter is only expected once the load has failed.
    await tester.pumpAndSettle();
    expect(find.text('ك'), findsOneWidget);
  });

  test('the monogram is the first letter, skipping punctuation and spaces', () {
    expect(photoMonogram('كرنب'), 'ك');
    expect(photoMonogram('«كرنب»'), 'ك');
    expect(photoMonogram('  ورق عنب'), 'و');
    expect(photoMonogram('Pizza'), 'P');
    expect(photoMonogram(''), '');
    expect(photoMonogram(null), '');
  });

  test('the tint is the same for the same name, every time', () {
    // A grid that reshuffled its colours on every open would look like noise
    // rather than a system, so the pick is a function of the name alone.
    for (final String name in <String>['كرنب', 'ملوخية', 'ارز بلبن', 'Pizza']) {
      expect(AppColors.photoTintFor(name), AppColors.photoTintFor(name));
      expect(AppColors.photoTints, contains(AppColors.photoTintFor(name)));
    }
    // The palette it draws from is the theme's own, not a colour invented here.
    expect(AppColors.photoTints, isNot(contains(AppColors.surfaceMuted)));
  });
}
