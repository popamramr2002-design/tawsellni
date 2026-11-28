import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/features/home/presentation/home_screen.dart';
import 'package:tawsellni/features/navigation/widgets/service_drawer.dart';

import 'support/navigation_harness.dart';

/// Part I — Home stays the service hub: three transport cards + the school
/// line. The grocery tile was a duplicate of the market entry in the drawer, so
/// it is deliberately gone from this grid.
void main() {
  testWidgets('renders the three service cards and the school card',
      (WidgetTester tester) async {
    await tester.pumpWidget(navigationApp(home: const HomeScreen()));
    await tester.pump();

    for (final String id in <String>['intra', 'inter', 'ship']) {
      expect(find.byKey(ValueKey<String>('home-card-$id')), findsOneWidget);
    }
    expect(find.byKey(const ValueKey<String>('home-card-grocery')), findsNothing);
    // The school line sits below the grid, so it has to be scrolled to.
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('home-card-school')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byKey(const ValueKey<String>('home-card-school')), findsOneWidget);
    expect(find.text('نقل داخل المدينة'), findsOneWidget);
    expect(find.text('نقل خارج المدينة'), findsOneWidget);
    expect(find.text('نقل مدرسي'), findsOneWidget);
    // No service grid and no mixed booking form on Home any more.
    expect(find.byKey(const ValueKey<String>('ride-from-field')), findsNothing);
  });

  testWidgets('Home carries no bottom navigation bar (Part J)',
      (WidgetTester tester) async {
    await tester.pumpWidget(navigationApp(home: const HomeScreen()));
    await tester.pump();

    // Part J removed the six-tab shell: the drawer is the only navigation, so
    // nothing may paint a bar under the content again.
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.byType(BottomNavigationBar), findsNothing);
    // `screenKey` sits on the Scaffold itself, so this is the home scaffold.
    final Scaffold scaffold =
        tester.widget<Scaffold>(find.byKey(const ValueKey<String>(HomeScreen.screenKey)));
    expect(scaffold.bottomNavigationBar, isNull);
  });

  testWidgets('opens the drawer from Home', (WidgetTester tester) async {
    await tester.pumpWidget(navigationApp(home: const HomeScreen()));
    await tester.pump();

    await openDrawer(tester, 'home');

    expect(find.byType(ServiceDrawer), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('drawer-item-market')), findsOneWidget);
  });
}
