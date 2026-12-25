import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/features/home/presentation/home_screen.dart';

import 'support/navigation_harness.dart';

/// Part I — one card opens one screen, the drawer opens another, and Back
/// returns to Home instead of walking through every service.
///
/// The ride tile opens the inside-city product (`/ride/intra`); between-city
/// travel keeps its own entry on Home (`home-travel`).
void main() {
  testWidgets('Home card → delivery screen → back → Home', (WidgetTester tester) async {
    await tester.pumpWidget(navigationApp(home: const HomeScreen()));
    await tester.pump();

    await tester.ensureVisible(find.byKey(const ValueKey<String>('home-card-delivery')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('home-card-delivery')));
    await tester.pumpAndSettle();

    // The tile now opens the service's own page first: what it is, how it is
    // priced and what it needs. The flow is one tap further, behind the button
    // that starts it. Home is still one Back away, which is the property this
    // test exists for.
    expect(find.byKey(const ValueKey<String>('service-details-start')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('service-details-start')));
    await tester.pumpAndSettle();
    expect(find.text('marker-ride-intra'), findsOneWidget);

    final NavigatorState navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
    navigator.pop();
    await tester.pumpAndSettle();
    navigator.pop();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>(HomeScreen.screenKey)), findsOneWidget);
  });

  testWidgets('Home travel entry → between-cities screen → back → Home',
      (WidgetTester tester) async {
    await tester.pumpWidget(navigationApp(home: const HomeScreen()));
    await tester.pump();

    // The travel entry sits under the service list, so it has to be scrolled to.
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('home-card-travel')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const ValueKey<String>('home-card-travel')));
    await tester.pumpAndSettle();
    expect(find.text('marker-ride-inter'), findsOneWidget);

    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>(HomeScreen.screenKey)), findsOneWidget);
  });

  testWidgets('Drawer → ride screen → back → Home', (WidgetTester tester) async {
    await tester.pumpWidget(navigationApp(home: const HomeScreen()));
    await tester.pump();

    await openDrawer(tester, 'home');
    await tester.tap(find.byKey(const ValueKey<String>('drawer-item-delivery')));
    await tester.pumpAndSettle();
    expect(find.text('marker-ride-intra'), findsOneWidget);

    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>(HomeScreen.screenKey)), findsOneWidget);
  });
}
