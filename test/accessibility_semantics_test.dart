import 'dart:ui' show Tristate;

import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/grocery/data/demo_grocery_repository.dart';
import 'package:tawsellni/features/grocery/domain/entities/product_model.dart';
import 'package:tawsellni/features/grocery/presentation/cart_screen.dart';
import 'package:tawsellni/features/grocery/presentation/grocery_home_screen.dart';
import 'package:tawsellni/features/grocery/providers/grocery_providers.dart';
import 'package:tawsellni/features/rides/presentation/ride_booking_screen.dart';
import 'package:tawsellni/features/rides/providers/ride_providers.dart';

import 'golden/golden_harness.dart';
import 'support/grocery_harness.dart';
import 'support/ride_harness.dart';

/// What a screen reader gets from the three entry screens.
///
/// A tap target that is only a painted `InkWell` is invisible to TalkBack: no
/// role, no name, and no "disabled" state. These tests read the semantics tree
/// the framework actually publishes and check the three flags that decide
/// whether a blind rider can complete the booking and the checkout.
void main() {
  setUpAll(loadGoldenFonts);

  Future<void> pump(WidgetTester tester, Widget screen, ProviderContainer container) async {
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
          home: Directionality(textDirection: TextDirection.rtl, child: screen),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  SemanticsData dataOf(WidgetTester tester, Finder finder) =>
      tester.getSemantics(finder).getSemanticsData();

  testWidgets('ride CTA is a disabled button until the route is priced',
      (WidgetTester tester) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    final ProviderContainer container = rideContainer();
    await pump(tester, const RideBookingScreen(), container);

    final SemanticsData cta = dataOf(tester, find.byKey(const ValueKey<String>('ride-cta')));
    expect(cta.flagsCollection.isButton, isTrue);
    expect(cta.flagsCollection.isEnabled, Tristate.isFalse,
        reason: 'an unpriced booking must announce itself as disabled');

    container.read(rideBookingProvider.notifier).setFrom(maadi());
    container.read(rideBookingProvider.notifier).setTo(dokki());
    container.read(rideBookingProvider.notifier).setPaymentMethod('cash');
    await tester.pump();

    final SemanticsData enabled = dataOf(tester, find.byKey(const ValueKey<String>('ride-cta')));
    expect(enabled.flagsCollection.isEnabled, Tristate.isTrue);
    expect(enabled.label, isNotEmpty, reason: 'the CTA needs a spoken name');
    handle.dispose();
  });

  testWidgets('every add-to-cart button names the product', (WidgetTester tester) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await pump(tester, const GroceryHomeScreen(), groceryContainer());

    final Finder add = find.byKey(const ValueKey<String>('grocery-add-$tomatoId'));
    final SemanticsData data = dataOf(tester, add);
    expect(data.flagsCollection.isButton, isTrue);
    expect(data.flagsCollection.isEnabled, Tristate.isTrue);
    expect(data.label, contains('طماطم'));
    handle.dispose();
  });

  testWidgets('an unavailable product still exposes a disabled add button',
      (WidgetTester tester) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    const GroceryProduct soldOut = GroceryProduct(
      id: 'gp-sold-out',
      name: 'عصير برتقال',
      price: 18,
      categoryId: 'gc-drinks',
      unit: 'زجاجة',
      active: false,
    );
    await pump(
      tester,
      const GroceryHomeScreen(),
      groceryContainer(
        repository: FixedGroceryRepository(catalogue: <GroceryProduct>[soldOut]),
      ),
    );

    final SemanticsData data =
        dataOf(tester, find.byKey(const ValueKey<String>('grocery-add-gp-sold-out')));
    expect(data.flagsCollection.isButton, isTrue);
    expect(data.flagsCollection.isEnabled, Tristate.isFalse);
    handle.dispose();
  });

  testWidgets('a cart line and its checkout are readable', (WidgetTester tester) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    final ProviderContainer container = groceryContainer();
    final GroceryProduct tomato = DemoGroceryRepository.demoProducts
        .firstWhere((GroceryProduct p) => p.id == tomatoId);
    container.read(groceryCartProvider.notifier).add(tomato, qty: 2);
    await pump(tester, const CartScreen(), container);

    final SemanticsData checkout =
        dataOf(tester, find.byKey(const ValueKey<String>('cart-checkout')));
    expect(checkout.flagsCollection.isButton, isTrue);
    expect(checkout.label, isNotEmpty);

    // The card itself is a grouping node; the name lives on the line's text, so
    // the check is that a screen reader can reach it at all.
    expect(
      find.bySemanticsLabel(RegExp(RegExp.escape(tomato.name))),
      findsWidgets,
      reason: 'a swipe-to-delete line without its product name is unusable',
    );
    handle.dispose();
  });
}
