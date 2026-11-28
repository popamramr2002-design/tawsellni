import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/grocery/presentation/grocery_home_screen.dart';
import 'package:tawsellni/features/rides/presentation/ride_booking_screen.dart';
import 'package:tawsellni/features/rider_orders/presentation/rider_home_screen.dart';

import 'golden/golden_harness.dart';
import 'support/grocery_harness.dart';
import 'support/ride_harness.dart';

/// RTL is the app's default reading direction, so the mirror is what users see
/// and the LTR layout is the one that can silently break. These tests render the
/// three entry screens both ways and assert the layout actually flips: a fixed
/// `EdgeInsets.only(left: …)` or a hard-coded `Alignment.centerLeft` renders the
/// same pixels in both directions, and the x of start-aligned content is where
/// that shows up.
///
/// The surface is 360 wide (the real phone width) but tall: height only exists
/// here to keep the whole screen laid out, never to assert on.
void main() {
  // The real typeface: Ahem makes Arabic labels several times wider and the
  // layout would overflow for a reason users never see.
  setUpAll(loadGoldenFonts);

  Future<void> pump(
    WidgetTester tester,
    Widget screen,
    ProviderContainer container, {
    required TextDirection direction,
  }) async {
    tester.view.physicalSize = const Size(360, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Directionality(textDirection: direction, child: screen),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  /// Start-aligned content: its x is near the right edge in RTL and near the
  /// left edge in LTR, which is the mirror in one number.
  Future<void> expectMirrored(
    WidgetTester tester,
    Widget Function() screen,
    ProviderContainer Function() container,
    Finder content,
  ) async {
    final ProviderContainer rtl = container();
    await pump(tester, screen(), rtl, direction: TextDirection.rtl);
    final double rtlX = tester.getTopLeft(content).dx;
    final ProviderContainer ltr = container();
    await pump(tester, screen(), ltr, direction: TextDirection.ltr);
    final double ltrX = tester.getTopLeft(content).dx;

    expect(rtlX, greaterThan(ltrX + 40),
        reason: 'a start-aligned element should sit on the right in RTL ($rtlX) '
            'and on the left in LTR ($ltrX)');
  }

  testWidgets('ride booking — the form mirrors in RTL', (WidgetTester tester) async {
    final Finder field = find.byKey(const ValueKey<String>('ride-from-field'));
    await expectMirrored(
      tester,
      () => const RideBookingScreen(),
      rideContainer,
      find.descendant(of: field, matching: find.byType(Text)).first,
    );
  });

  testWidgets('grocery — the catalogue mirrors in RTL', (WidgetTester tester) async {
    await expectMirrored(
      tester,
      () => const GroceryHomeScreen(),
      groceryContainer,
      find.byKey(const ValueKey<String>('grocery-product-$tomatoId')),
    );
  });

  testWidgets('rider home — the screen mirrors in RTL', (WidgetTester tester) async {
    // «نمط الرحلة» is a start-aligned section label inside the scrolling body.
    await expectMirrored(
      tester,
      () => const RiderHomeScreen(),
      () => ProviderContainer(),
      find.text('نمط الرحلة'),
    );
  });

  testWidgets('direction reaches widgets inside the screen', (WidgetTester tester) async {
    await pump(tester, const GroceryHomeScreen(), groceryContainer(),
        direction: TextDirection.rtl);
    expect(
      Directionality.of(tester.element(find.byType(GroceryHomeScreen))),
      TextDirection.rtl,
    );
    expect(
      Directionality.of(tester.element(find.byKey(const ValueKey<String>('grocery-search')))),
      TextDirection.rtl,
      reason: 'the search field has to inherit the screen direction, not a default',
    );
  });
}
