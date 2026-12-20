import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/features/home/presentation/home_screen.dart';

import 'support/navigation_harness.dart';

/// Part I — one card opens one screen, the drawer opens another, and Back
/// returns to Home instead of walking through every service.
void main() {
  testWidgets('Home card → delivery screen → back → Home', (WidgetTester tester) async {
    await tester.pumpWidget(navigationApp(home: const HomeScreen()));
    await tester.pump();

    await tester.ensureVisible(find.byKey(const ValueKey<String>('home-card-delivery')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('home-card-delivery')));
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
    expect(find.text('marker-ride'), findsOneWidget);

    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>(HomeScreen.screenKey)), findsOneWidget);
  });
}
